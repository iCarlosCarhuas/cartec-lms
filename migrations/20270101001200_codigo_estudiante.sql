-- =====================================================================
-- Migración 12: código de estudiante y perfil del alumno en el dashboard.
--
-- Código: único por academia, lo pone la base al dar de alta el correo.
-- Formato PREFIJO-AÑO-NNNN, por ejemplo CAR-2027-0001:
--   * PREFIJO: las 3 primeras letras del slug de la academia (multitenant:
--     cada academia tiene su serie).
--   * AÑO: el del alta, para ordenar y reconocer promociones.
--   * NNNN: un contador por academia y año, en una tabla (no max()+1):
--     dos altas a la vez nunca reciben el mismo número.
-- Nunca cambia, aunque cambie el correo o se revoque el acceso.
-- =====================================================================

create table private.contadores (
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  nombre    text not null,
  valor     integer not null default 0,
  primary key (tenant_id, nombre)
);

create function private.siguiente_numero(p_tenant uuid, p_nombre text) returns integer
  language sql volatile security definer set search_path = ''
as $$
  insert into private.contadores as c (tenant_id, nombre, valor) values (p_tenant, p_nombre, 1)
  on conflict (tenant_id, nombre) do update set valor = c.valor + 1
  returning c.valor;
$$;
revoke all on function private.siguiente_numero(uuid, text) from public;

create function private.nuevo_codigo_estudiante(p_tenant uuid, p_fecha timestamptz default now()) returns text
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_prefijo text;
  v_anio    text := to_char(p_fecha at time zone 'America/Lima', 'YYYY');
begin
  select upper(left(regexp_replace(t.slug, '[^a-zA-Z0-9]', '', 'g'), 3)) into v_prefijo
    from public.tenants t where t.id = p_tenant;
  return coalesce(nullif(v_prefijo, ''), 'EST') || '-' || v_anio || '-'
         || lpad(private.siguiente_numero(p_tenant, 'estudiante-' || v_anio)::text, 4, '0');
end;
$$;
revoke all on function private.nuevo_codigo_estudiante(uuid, timestamptz) from public;

alter table public.alumnos_autorizados add column codigo text;

-- Los que ya existían reciben código en el orden en que se dieron de alta.
do $$
declare r record;
begin
  for r in select id, tenant_id, creado_en from public.alumnos_autorizados where codigo is null order by creado_en, id loop
    update public.alumnos_autorizados set codigo = private.nuevo_codigo_estudiante(r.tenant_id, r.creado_en) where id = r.id;
  end loop;
end $$;

alter table public.alumnos_autorizados
  alter column codigo set not null,
  add constraint alumnos_autorizados_codigo_formato check (codigo ~ '^[A-Z0-9]{1,3}-[0-9]{4}-[0-9]{4,}$'),
  add constraint alumnos_autorizados_codigo_unico unique (tenant_id, codigo);

create function private.poner_codigo_estudiante() returns trigger
  language plpgsql security definer set search_path = ''
as $$
begin
  if tg_op = 'INSERT' then
    new.codigo := private.nuevo_codigo_estudiante(new.tenant_id, coalesce(new.creado_en, now()));
  elsif new.codigo is distinct from old.codigo then
    new.codigo := old.codigo;  -- el código no se cambia
  end if;
  return new;
end;
$$;
create trigger alumnos_autorizados_codigo before insert or update of codigo on public.alumnos_autorizados
  for each row execute function private.poner_codigo_estudiante();

-- La lista del dashboard ahora trae el código (cambia el tipo: se recrea).
drop function public.autorizados_de(uuid);
create function public.autorizados_de(p_tenant uuid)
  returns table (id uuid, codigo text, email text, nombre text, cuenta_creada boolean, plan text, inicio date, vence date,
                 estado text, dias_restantes integer, motivo_revocacion text, creado_en timestamptz)
  language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.tengo_rol(p_tenant, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  return query
    with ultima as (
      select distinct on (s.autorizado_id) s.autorizado_id, s.inicio, s.vence, pl.nombre as plan
      from public.suscripciones s
      join public.planes pl on pl.id = s.plan_id
      where s.tenant_id = p_tenant and s.cancelada_en is null
      order by s.autorizado_id, s.vence desc
    ), vigente as (
      select s.autorizado_id from public.suscripciones s
      where s.tenant_id = p_tenant and s.cancelada_en is null and private.hoy() between s.inicio and s.vence
      group by s.autorizado_id
    )
    select a.id, a.codigo, a.email, a.nombre, a.usuario_id is not null, u.plan, u.inicio, u.vence,
           case when a.revocado_en is not null then 'revocado'
                when u.vence is null then 'sin_periodo'
                when v.autorizado_id is not null then
                  case when u.vence - private.hoy() <= 7 then 'por_vencer' else 'vigente' end
                when u.inicio > private.hoy() then 'programado'
                else 'vencido' end,
           case when u.vence is null then null else (u.vence - private.hoy())::integer end,
           a.motivo_revocacion, a.creado_en
    from public.alumnos_autorizados a
    left join ultima u on u.autorizado_id = a.id
    left join vigente v on v.autorizado_id = a.id
    where a.tenant_id = p_tenant
    order by (a.revocado_en is not null), u.vence nulls first, a.nombre
    limit 1000;
end;
$$;
revoke all on function public.autorizados_de(uuid) from public;
grant execute on function public.autorizados_de(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- Perfil de un alumno (solo admin de su academia): datos, periodos,
-- cursos con avance y certificado, y aperturas de materiales.
-- Los pagos ya salen de pagos_de(tenant, autorizado).
-- ---------------------------------------------------------------------
create function public.perfil_alumno(p_autorizado uuid) returns jsonb
  language plpgsql stable security definer set search_path = ''
as $$
declare
  a public.alumnos_autorizados := private.autorizado_de_mi_institucion(p_autorizado);
begin
  return jsonb_build_object(
    'id', a.id, 'codigo', a.codigo, 'email', a.email, 'nombre', a.nombre,
    'cuenta_creada', a.usuario_id is not null, 'alta', a.creado_en,
    'revocado_en', a.revocado_en, 'motivo_revocacion', a.motivo_revocacion,
    'periodos', coalesce((
      select jsonb_agg(jsonb_build_object('plan', pl.nombre, 'inicio', s.inicio, 'vence', s.vence,
                                          'cancelada', s.cancelada_en is not null) order by s.inicio desc)
        from public.suscripciones s join public.planes pl on pl.id = s.plan_id
       where s.autorizado_id = a.id), '[]'::jsonb),
    'cursos', coalesce((
      select jsonb_agg(jsonb_build_object(
               'curso_id', c.id, 'titulo', c.titulo, 'inscrito_en', i.creado_en, 'estado', i.estado,
               'lecciones', (select count(*) from public.lecciones l where l.curso_id = c.id),
               'completadas', (select count(*) from public.progreso_lecciones p where p.inscripcion_id = i.id),
               'certificado', (select ce.codigo from public.certificados ce where ce.inscripcion_id = i.id))
             order by i.creado_en desc)
        from public.inscripciones i join public.cursos c on c.id = i.curso_id
       where a.usuario_id is not null and i.alumno_id = a.usuario_id and i.tenant_id = a.tenant_id), '[]'::jsonb),
    'aperturas_30_dias', (select count(*) from public.accesos_material m
                           where a.usuario_id is not null and m.usuario_id = a.usuario_id
                             and m.tenant_id = a.tenant_id and m.abierto_en > now() - interval '30 days'),
    'ultima_apertura', (select max(m.abierto_en) from public.accesos_material m
                         where a.usuario_id is not null and m.usuario_id = a.usuario_id and m.tenant_id = a.tenant_id)
  );
end;
$$;
revoke all on function public.perfil_alumno(uuid) from public;
grant execute on function public.perfil_alumno(uuid) to authenticated;

-- El alumno ve su propio código (para dárselo a la academia si pregunta).
create function public.mi_codigo_estudiante(p_tenant uuid) returns text
  language sql stable security definer set search_path = ''
as $$
  select a.codigo from public.alumnos_autorizados a
   where a.tenant_id = p_tenant and a.usuario_id = (select auth.uid());
$$;
revoke all on function public.mi_codigo_estudiante(uuid) from public;
grant execute on function public.mi_codigo_estudiante(uuid) to authenticated;
