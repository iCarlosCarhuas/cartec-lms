-- =====================================================================
-- Migración 5: bitácora (auditoría) y reportes
-- ---------------------------------------------------------------------
-- * bitacora: tabla PARTICIONADA por fecha (una partición por año).
--   Crece sin límite, así que particionar permite borrar o archivar
--   años viejos en un instante (DROP de la partición) y que las
--   consultas por fecha solo lean la partición que toca.
--   Las particiones viven en "private": nadie las consulta directo.
-- * Solo triggers escriben en la bitácora (OWASP A09: registro).
-- * mv_resumen_curso: VISTA MATERIALIZADA para reportes pesados.
--   Se refresca sola cuando tiene más de 15 minutos (sin cron).
-- =====================================================================

create table public.bitacora (
  id         bigint generated always as identity,
  tenant_id  uuid not null,
  actor_id   text,                     -- quién (auth.uid()); NULL si fue el sistema
  accion     text not null,            -- 'intento.enviado', 'membresia.alta', ...
  entidad    text not null,
  entidad_id text not null,
  detalle    jsonb not null default '{}'::jsonb,
  creado_en  timestamptz not null default now(),
  primary key (id, creado_en)          -- la PK debe incluir la clave de partición
) partition by range (creado_en);

create table private.bitacora_2026 partition of public.bitacora
  for values from ('2026-01-01') to ('2027-01-01');
create table private.bitacora_2027 partition of public.bitacora
  for values from ('2027-01-01') to ('2028-01-01');
create table private.bitacora_default partition of public.bitacora default;

create index bitacora_tenant_fecha_idx on public.bitacora (tenant_id, creado_en desc);

-- Crea la partición de un año (llamar una vez al año, p. ej. desde una
-- función programada). Idempotente.
create function private.crear_particion_bitacora(p_anio integer) returns void
  language plpgsql security definer set search_path = ''
as $$
begin
  execute format(
    'create table if not exists private.%I partition of public.bitacora for values from (%L) to (%L)',
    'bitacora_' || p_anio, make_date(p_anio, 1, 1), make_date(p_anio + 1, 1, 1));
end;
$$;
revoke all on function private.crear_particion_bitacora(integer) from public;

alter table public.bitacora enable row level security;
create policy bitacora_admin on public.bitacora for select to authenticated
  using (private.tengo_rol(tenant_id, array['admin']));
grant select on public.bitacora to authenticated;   -- sin insert/update/delete

-- Trigger genérico de auditoría
create function private.auditar() returns trigger
  language plpgsql security definer set search_path = ''
as $$
declare
  v_fila jsonb := case when tg_op = 'DELETE' then to_jsonb(old) else to_jsonb(new) end;
  v_id   text  := coalesce(v_fila ->> 'id', concat_ws(':', v_fila ->> 'tenant_id', v_fila ->> 'usuario_id', v_fila ->> 'rol'));
  v_det  jsonb;
begin
  v_det := case tg_table_name
    when 'intentos'     then jsonb_build_object('nota', v_fila -> 'nota', 'aprobado', v_fila -> 'aprobado',
                                                'evaluacion_id', v_fila -> 'evaluacion_id', 'numero', v_fila -> 'numero')
    when 'membresias'   then jsonb_build_object('usuario_id', v_fila -> 'usuario_id', 'rol', v_fila -> 'rol',
                                                'rol_anterior', case when tg_op = 'UPDATE' then to_jsonb(old) -> 'rol' end)
    when 'certificados' then jsonb_build_object('inscripcion_id', v_fila -> 'inscripcion_id')
    when 'cursos'       then jsonb_build_object('estado', v_fila -> 'estado',
                                                'estado_anterior', case when tg_op = 'UPDATE' then to_jsonb(old) -> 'estado' end)
    else '{}'::jsonb end;

  insert into public.bitacora (tenant_id, actor_id, accion, entidad, entidad_id, detalle)
  values ((v_fila ->> 'tenant_id')::uuid, (select auth.uid()),
          tg_table_name || '.' || lower(tg_op), tg_table_name, v_id, v_det);
  return null;  -- AFTER trigger
end;
$$;
revoke all on function private.auditar() from public;

create trigger intentos_auditar after insert on public.intentos
  for each row execute function private.auditar();
create trigger membresias_auditar after insert or update or delete on public.membresias
  for each row execute function private.auditar();
create trigger certificados_auditar after insert on public.certificados
  for each row execute function private.auditar();
create trigger cursos_auditar after update of estado on public.cursos
  for each row when (old.estado is distinct from new.estado)
  execute function private.auditar();

-- ---------------------------------------------------------------------
-- Vista materializada de reportes por curso.
-- Una vista materializada NO tiene RLS, así que vive en private y solo
-- se lee a través de funciones que filtran por institución y rol.
-- ---------------------------------------------------------------------
create materialized view private.mv_resumen_curso as
select
  c.tenant_id,
  c.id                                         as curso_id,
  c.titulo,
  c.estado,
  count(distinct i.id)                         as inscritos,
  count(distinct ce.id)                        as certificados,
  coalesce(round(avg(av.porcentaje), 1), 0)    as avance_promedio,
  count(distinct t.id)                         as intentos,
  coalesce(round(avg(t.nota), 1), 0)           as nota_promedio,
  coalesce(round(100.0 * count(distinct t.id) filter (where t.aprobado)
                 / nullif(count(distinct t.id), 0), 1), 0) as tasa_aprobacion
from public.cursos c
left join public.inscripciones i on i.curso_id = c.id and i.estado = 'activa'
left join public.certificados ce on ce.inscripcion_id = i.id
left join public.intentos t on t.inscripcion_id = i.id
left join lateral (
  select 100.0 * count(p.leccion_id)
         / nullif((select count(*) from public.lecciones l where l.curso_id = c.id), 0) as porcentaje
  from public.progreso_lecciones p where p.inscripcion_id = i.id
) av on true
group by c.tenant_id, c.id, c.titulo, c.estado;

-- Índice único: requisito para REFRESH ... CONCURRENTLY (no bloquea lecturas).
create unique index mv_resumen_curso_pk on private.mv_resumen_curso (curso_id);
create index mv_resumen_curso_tenant on private.mv_resumen_curso (tenant_id);

create table private.refrescos (
  vista         text primary key,
  refrescado_en timestamptz not null
);
insert into private.refrescos values ('mv_resumen_curso', '-infinity');  -- el primer uso la llena

-- Refresca si está vieja. pg_try_advisory_xact_lock evita que dos
-- peticiones refresquen a la vez (la segunda usa los datos actuales).
create function private.refrescar_si_vieja(p_max_edad interval default interval '15 minutes')
  returns void
  language plpgsql volatile security definer set search_path = ''
as $$
begin
  if (select r.refrescado_en from private.refrescos r where r.vista = 'mv_resumen_curso') < now() - p_max_edad
     and pg_try_advisory_xact_lock(hashtext('mv_resumen_curso')) then
    refresh materialized view concurrently private.mv_resumen_curso;
    update private.refrescos set refrescado_en = now() where vista = 'mv_resumen_curso';
  end if;
end;
$$;
revoke all on function private.refrescar_si_vieja(interval) from public;

-- Reporte de la institución: solo admin o docente de esa institución.
create function public.resumen_institucion(p_tenant uuid)
  returns table (curso_id uuid, titulo text, estado text, inscritos bigint, certificados bigint,
                 avance_promedio numeric, intentos bigint, nota_promedio numeric,
                 tasa_aprobacion numeric)
  language plpgsql volatile security definer set search_path = ''
as $$
begin
  if not private.tengo_rol(p_tenant, array['admin', 'docente']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  perform private.refrescar_si_vieja();
  return query
    select m.curso_id, m.titulo, m.estado, m.inscritos, m.certificados, m.avance_promedio,
           m.intentos, m.nota_promedio, m.tasa_aprobacion
    from private.mv_resumen_curso m
    where m.tenant_id = p_tenant
    order by m.inscritos desc, m.titulo;
end;
$$;
revoke all on function public.resumen_institucion(uuid) from public;
grant execute on function public.resumen_institucion(uuid) to authenticated;

-- Cifras públicas para la portada: solo totales, nunca filas
-- (patrón "conteos públicos sobre filas privadas").
create function public.estadisticas_publicas(p_slug text)
  returns table (cursos_activos bigint, alumnos bigint, certificados bigint, tasa_aprobacion numeric)
  language plpgsql volatile security definer set search_path = ''
as $$
begin
  perform private.refrescar_si_vieja();
  return query
    select count(*) filter (where m.estado = 'publicado'),
           coalesce(sum(m.inscritos), 0)::bigint,
           coalesce(sum(m.certificados), 0)::bigint,
           coalesce(round(sum(m.tasa_aprobacion * m.intentos) / nullif(sum(m.intentos), 0), 1), 0)
    from private.mv_resumen_curso m
    join public.tenants t on t.id = m.tenant_id
    where t.slug = p_slug;
end;
$$;
revoke all on function public.estadisticas_publicas(text) from public;
grant execute on function public.estadisticas_publicas(text) to anon, authenticated;
