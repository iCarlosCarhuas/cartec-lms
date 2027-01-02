-- =====================================================================
-- MATRÍCULA POR GRUPOS
--
--   periodo (mes, ciclo…: inicio y fin)
--     └─ grupo (aula + turno: "5to A · Mañana")
--          ├─ cursos del grupo            (grupo_cursos)
--          │    └─ horarios semanales     (horarios: día, hora, lugar)
--          └─ alumnos matriculados        (matriculas → alumnos_autorizados)
--
-- Reglas:
--   * Un alumno tiene UNA matrícula activa por periodo (índice parcial).
--   * Trasladar = cerrar la matrícula (estado 'trasladada', con a dónde fue)
--     y abrir otra en el grupo nuevo. El avance y las notas NO se tocan,
--     porque viven en inscripciones (alumno + curso), no en el grupo.
--   * Casos sueltos por alumno: un curso extra o un curso retirado dentro
--     del periodo (asignaciones_curso).
--   * Si la academia activa "matricula_por_grupos", el alumno solo ve los
--     cursos de su grupo del periodo VIGENTE (hoy entre inicio y fin), y
--     además sigue necesitando su acceso pagado vigente (suscripciones).
--   * Docentes a cargo por curso (y opcionalmente por grupo). El autor es
--     cursos.docente_id (quien lo creó).
--
-- Todas las tablas llevan tenant_id y claves compuestas para que nada se
-- mezcle entre academias; se escriben solo por funciones (admin).
-- =====================================================================

alter table public.tenants add column matricula_por_grupos boolean not null default false;
grant select (matricula_por_grupos) on public.tenants to authenticated;

-- ---------------------------------------------------------------------
-- Normalizar texto para buscar sin importar tildes ni mayúsculas, y un
-- parecido por trigramas para tolerar errores de tipeo (sin extensiones).
-- ---------------------------------------------------------------------
create function private.normal(p text) returns text
  language sql immutable parallel safe set search_path = ''
as $$
  select lower(translate(coalesce(p, ''), 'ÁÉÍÓÚÜÑáéíóúüñÀÈÌÒÙàèìòùÂÊÎÔÛâêîôû', 'AEIOUUNaeiouunAEIOUaeiouAEIOUaeiou'))
$$;
grant execute on function private.normal(text) to authenticated;

create function private.trigramas(p text) returns text[]
  language sql immutable parallel safe set search_path = ''
as $$
  select coalesce(array_agg(distinct substr(t, i, 3)), '{}')
  from (select '  ' || private.normal(p) || ' ' as t) x, generate_series(1, greatest(length(t) - 2, 0)) i
$$;

-- 0 a 1: cuántos trigramas comparten (como pg_trgm, sin instalarlo).
create function private.parecido(a text, b text) returns real
  language sql immutable parallel safe set search_path = ''
as $$
  with x as (select private.trigramas(a) ta, private.trigramas(b) tb)
  select case when cardinality(ta) + cardinality(tb) = 0 then 0
              else (select count(*) from unnest(ta) t where t = any (tb))::real
                   / greatest(cardinality(ta), cardinality(tb)) end
  from x
$$;
grant execute on function private.trigramas(text), private.parecido(text, text) to authenticated;

-- ¿El texto cumple la búsqueda? Cada palabra buscada tiene que estar
-- (sin tildes ni mayúsculas) o parecerse a una palabra del texto
-- ("alumma" encuentra "Alumna"; "cartec" encuentra "CAR-2027-0001" no).
create function private.coincide(p_donde text, p_busca text) returns boolean
  language sql immutable parallel safe set search_path = ''
as $$
  select btrim(coalesce(p_busca, '')) = ''
      or not exists (
           select 1 from regexp_split_to_table(private.normal(btrim(p_busca)), '\s+') w
           where w <> '' and strpos(private.normal(p_donde), w) = 0
             and not exists (select 1 from regexp_split_to_table(private.normal(p_donde), '[^a-z0-9@._-]+') t
                             where t <> '' and length(w) >= 3 and private.parecido(t, w) >= 0.5))
$$;
grant execute on function private.coincide(text, text) to authenticated;

-- ---------------------------------------------------------------------
-- Tablas
-- ---------------------------------------------------------------------
create table public.periodos (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null references public.tenants (id) on delete cascade,
  nombre     text not null check (length(btrim(nombre)) between 2 and 60),
  inicio     date not null,
  fin        date not null,
  -- El plan que se vende para este periodo (opcional): ayuda a ver quién
  -- tiene el acceso pagado hasta el final.
  plan_id    uuid,
  creado_en  timestamptz not null default now(),
  unique (tenant_id, nombre),
  unique (tenant_id, id),
  check (fin >= inicio),
  foreign key (plan_id, tenant_id) references public.planes (id, tenant_id)
);
create index periodos_fechas_idx on public.periodos (tenant_id, inicio, fin);

create table public.grupos (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null,
  periodo_id uuid not null,
  nombre     text not null check (length(btrim(nombre)) between 1 and 60),
  turno      text check (turno in ('manana', 'tarde', 'noche', 'otro')),
  cupo       integer check (cupo between 1 and 1000),
  creado_en  timestamptz not null default now(),
  unique (periodo_id, nombre),
  unique (tenant_id, id),
  unique (id, periodo_id),
  foreign key (tenant_id, periodo_id) references public.periodos (tenant_id, id) on delete cascade
);
create index grupos_periodo_idx on public.grupos (tenant_id, periodo_id);

create table public.grupo_cursos (
  tenant_id uuid not null,
  grupo_id  uuid not null,
  curso_id  uuid not null,
  primary key (grupo_id, curso_id),
  foreign key (tenant_id, grupo_id) references public.grupos (tenant_id, id) on delete cascade,
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade
);
create index grupo_cursos_curso_idx on public.grupo_cursos (curso_id);

create table public.horarios (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null,
  grupo_id    uuid not null,
  curso_id    uuid not null,
  dia         smallint not null check (dia between 1 and 7),   -- 1 = lunes … 7 = domingo
  hora_inicio time not null,
  hora_fin    time not null,
  lugar       text check (lugar is null or length(lugar) <= 80),   -- aula, enlace de Meet no
  check (hora_fin > hora_inicio),
  foreign key (grupo_id, curso_id) references public.grupo_cursos (grupo_id, curso_id) on delete cascade,
  foreign key (tenant_id, grupo_id) references public.grupos (tenant_id, id) on delete cascade
);
create index horarios_grupo_idx on public.horarios (grupo_id, dia, hora_inicio);

-- Docentes a cargo de un curso: en general (grupo nulo) o en un grupo.
create table public.docentes_a_cargo (
  id         uuid primary key default gen_random_uuid(),
  tenant_id  uuid not null,
  curso_id   uuid not null,
  grupo_id   uuid,
  usuario_id text not null references public.perfiles (usuario_id) on delete cascade,
  unique nulls not distinct (curso_id, grupo_id, usuario_id),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade,
  foreign key (tenant_id, grupo_id) references public.grupos (tenant_id, id) on delete cascade
);
create index docentes_a_cargo_usuario_idx on public.docentes_a_cargo (usuario_id);
create index docentes_a_cargo_grupo_idx on public.docentes_a_cargo (grupo_id);

create table public.matriculas (
  id            uuid primary key default gen_random_uuid(),
  tenant_id     uuid not null,
  autorizado_id uuid not null references public.alumnos_autorizados (id) on delete cascade,
  grupo_id      uuid not null,
  periodo_id    uuid not null,
  estado        text not null default 'activa' check (estado in ('activa', 'retirada', 'trasladada')),
  desde         date not null default private.hoy(),
  hasta         date,
  trasladada_a  uuid references public.matriculas (id) on delete set null,
  creado_por    text references public.perfiles (usuario_id) on delete set null,
  creado_en     timestamptz not null default now(),
  -- El periodo es el del grupo (no se puede desalinear).
  foreign key (grupo_id, periodo_id) references public.grupos (id, periodo_id) on delete cascade,
  check ((estado = 'activa') = (hasta is null)),
  check (estado <> 'trasladada' or trasladada_a is not null)
);
create unique index matriculas_una_activa_por_periodo on public.matriculas (autorizado_id, periodo_id) where estado = 'activa';
create index matriculas_grupo_idx on public.matriculas (grupo_id, estado);
create index matriculas_tenant_idx on public.matriculas (tenant_id, periodo_id);
create index matriculas_creador_idx on public.matriculas (creado_por);
create index matriculas_traslado_idx on public.matriculas (trasladada_a);

-- Excepciones por alumno dentro de un periodo.
create table public.asignaciones_curso (
  id            uuid primary key default gen_random_uuid(),
  tenant_id     uuid not null,
  autorizado_id uuid not null references public.alumnos_autorizados (id) on delete cascade,
  curso_id      uuid not null,
  periodo_id    uuid not null,
  tipo          text not null check (tipo in ('extra', 'retiro')),
  creado_en     timestamptz not null default now(),
  unique (autorizado_id, curso_id, periodo_id),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade,
  foreign key (tenant_id, periodo_id) references public.periodos (tenant_id, id) on delete cascade
);
create index asignaciones_periodo_idx on public.asignaciones_curso (periodo_id);
create index asignaciones_curso_idx on public.asignaciones_curso (curso_id);

-- Índices para cada clave foránea (la auditoría lo exige: borrar en
-- cascada y unir sin recorrer tablas enteras).
create index periodos_plan_idx on public.periodos (plan_id, tenant_id);
create index grupo_cursos_tenant_grupo_idx on public.grupo_cursos (tenant_id, grupo_id);
create index grupo_cursos_tenant_curso_idx on public.grupo_cursos (tenant_id, curso_id);
create index horarios_grupo_curso_idx on public.horarios (grupo_id, curso_id);
create index horarios_tenant_grupo_idx on public.horarios (tenant_id, grupo_id);
create index docentes_a_cargo_tenant_curso_idx on public.docentes_a_cargo (tenant_id, curso_id);
create index docentes_a_cargo_tenant_grupo_idx on public.docentes_a_cargo (tenant_id, grupo_id);
create index matriculas_grupo_periodo_idx on public.matriculas (grupo_id, periodo_id);
create index asignaciones_tenant_curso_idx on public.asignaciones_curso (tenant_id, curso_id);
create index asignaciones_tenant_periodo_idx on public.asignaciones_curso (tenant_id, periodo_id);

-- Lectura: admin y docentes de la academia. El alumno usa mis_cursos_asignados y mi_calendario.
do $$
declare t text;
begin
  foreach t in array array['periodos', 'grupos', 'grupo_cursos', 'horarios', 'docentes_a_cargo', 'matriculas',
                           'asignaciones_curso'] loop
    execute format('alter table public.%I enable row level security', t);
    execute format($p$create policy %I on public.%I for select to authenticated
                      using (private.tengo_rol(tenant_id, array['admin', 'docente']))$p$, t || '_equipo_select', t);
    execute format('grant select on public.%I to authenticated', t);
  end loop;
end $$;

-- ---------------------------------------------------------------------
-- ¿Qué cursos le tocan HOY a un alumno? Los de su grupo en el periodo
-- vigente, más los extra, menos los retirados.
-- ---------------------------------------------------------------------
create function private.cursos_asignados(p_tenant uuid, p_usuario text) returns setof uuid
  language sql stable security definer set search_path = ''
as $$
  with yo as (
    select a.id from public.alumnos_autorizados a
    where a.tenant_id = p_tenant and a.usuario_id = p_usuario and a.revocado_en is null
  ), vigentes as (
    select p.id from public.periodos p where p.tenant_id = p_tenant and private.hoy() between p.inicio and p.fin
  )
  (select gc.curso_id
     from public.matriculas m
     join public.grupo_cursos gc on gc.grupo_id = m.grupo_id
    where m.autorizado_id in (select id from yo) and m.estado = 'activa' and m.periodo_id in (select id from vigentes)
   union
   select x.curso_id from public.asignaciones_curso x
    where x.autorizado_id in (select id from yo) and x.tipo = 'extra' and x.periodo_id in (select id from vigentes))
  except
  select x.curso_id from public.asignaciones_curso x
   where x.autorizado_id in (select id from yo) and x.tipo = 'retiro' and x.periodo_id in (select id from vigentes)
$$;
revoke all on function private.cursos_asignados(uuid, text) from public;
grant execute on function private.cursos_asignados(uuid, text) to authenticated;

-- ¿Puede quien llama ver este curso como alumno, según la matrícula?
-- Si la academia no usa matrícula por grupos, siempre sí.
create function private.curso_permitido(p_tenant uuid, p_curso uuid) returns boolean
  language sql stable security definer set search_path = ''
as $$
  select not coalesce((select t.matricula_por_grupos from public.tenants t where t.id = p_tenant), false)
      or private.tengo_rol(p_tenant, array['admin', 'docente'])
      or p_curso in (select private.cursos_asignados(p_tenant, (select auth.uid())))
$$;
revoke all on function private.curso_permitido(uuid, uuid) from public;
grant execute on function private.curso_permitido(uuid, uuid) to authenticated;

create or replace function private.mis_inscripciones_activas() returns setof uuid
  language sql stable security definer set search_path = ''
as $$
  select i.id from public.inscripciones i
  where i.alumno_id = (select auth.uid()) and i.estado = 'activa' and private.tengo_acceso(i.tenant_id)
    and private.curso_permitido(i.tenant_id, i.curso_id)
$$;

create or replace function private.inscrito_en(p_curso uuid) returns boolean
  language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.inscripciones i
                 where i.curso_id = p_curso and i.alumno_id = (select auth.uid())
                   and i.estado = 'activa' and private.tengo_acceso(i.tenant_id)
                   and private.curso_permitido(i.tenant_id, i.curso_id))
$$;

-- Inscribirse a mano solo a un curso permitido.
create or replace function public.inscribirme(p_curso uuid) returns uuid
  language plpgsql volatile security invoker set search_path = ''
as $$
declare v_id uuid; v_tenant uuid;
begin
  select c.tenant_id into v_tenant from public.cursos c where c.id = p_curso;
  if v_tenant is not null and not private.curso_permitido(v_tenant, p_curso) then
    raise exception 'CURSO_NO_ASIGNADO' using errcode = 'P0001';
  end if;
  insert into public.inscripciones (curso_id) values (p_curso)
  on conflict (curso_id, alumno_id) do update set estado = 'activa'
  returning id into v_id;
  return v_id;
end;
$$;

-- Crea las inscripciones (donde vive el avance) de los cursos que le
-- tocan al alumno, si ya tiene cuenta. No borra nada: al retirar o
-- trasladar, el avance queda guardado para cuando vuelva a tocarle.
create function private.sincronizar_inscripciones(p_autorizado uuid) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare a public.alumnos_autorizados;
begin
  select * into a from public.alumnos_autorizados where id = p_autorizado;
  if a.usuario_id is null then
    return;
  end if;
  insert into public.inscripciones (tenant_id, curso_id, alumno_id)
  select a.tenant_id, c, a.usuario_id from private.cursos_asignados(a.tenant_id, a.usuario_id) c
  on conflict (curso_id, alumno_id) do update set estado = 'activa';
end;
$$;
revoke all on function private.sincronizar_inscripciones(uuid) from public;

-- Cuando el alumno crea su cuenta (se llena usuario_id), recibe sus cursos.
create function private.al_vincular_cuenta() returns trigger
  language plpgsql security definer set search_path = ''
as $$
begin
  perform private.sincronizar_inscripciones(new.id);
  return new;
end;
$$;
create trigger alumnos_autorizados_sincronizar after update of usuario_id on public.alumnos_autorizados
  for each row when (new.usuario_id is not null and old.usuario_id is distinct from new.usuario_id)
  execute function private.al_vincular_cuenta();

-- ---------------------------------------------------------------------
-- Escrituras (solo admin)
-- ---------------------------------------------------------------------
create function private.exigir_admin(p_tenant uuid) returns void
  language plpgsql stable security definer set search_path = ''
as $$
begin
  if p_tenant is null or not private.tengo_rol(p_tenant, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
end;
$$;
revoke all on function private.exigir_admin(uuid) from public;

create function public.usar_matricula_por_grupos(p_tenant uuid, p_usar boolean) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
begin
  perform private.exigir_admin(p_tenant);
  update public.tenants set matricula_por_grupos = p_usar where id = p_tenant;
end;
$$;

create function public.guardar_periodo(p_tenant uuid, p_id uuid, p_nombre text, p_inicio date, p_fin date,
                                       p_plan uuid default null) returns uuid
  language plpgsql volatile security definer set search_path = ''
as $$
declare v_id uuid;
begin
  perform private.exigir_admin(p_tenant);
  if p_fin < p_inicio then
    raise exception 'RESPUESTA_INVALIDA: el fin va después del inicio' using errcode = '22023';
  end if;
  if p_id is null then
    insert into public.periodos (tenant_id, nombre, inicio, fin, plan_id)
    values (p_tenant, btrim(p_nombre), p_inicio, p_fin, p_plan) returning id into v_id;
  else
    update public.periodos set nombre = btrim(p_nombre), inicio = p_inicio, fin = p_fin, plan_id = p_plan
    where id = p_id and tenant_id = p_tenant returning id into v_id;
    if v_id is null then
      raise exception 'NO_EXISTE' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
exception when unique_violation then
  raise exception 'NOMBRE_REPETIDO' using errcode = 'P0001';
end;
$$;

create function public.eliminar_periodo(p_periodo uuid) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare v_tenant uuid := (select tenant_id from public.periodos where id = p_periodo);
begin
  perform private.exigir_admin(v_tenant);
  if exists (select 1 from public.matriculas where periodo_id = p_periodo and estado = 'activa') then
    raise exception 'TIENE_ALUMNOS_ACTIVOS' using errcode = 'P0001';
  end if;
  delete from public.periodos where id = p_periodo;
end;
$$;

create function public.guardar_grupo(p_periodo uuid, p_id uuid, p_nombre text, p_turno text default null,
                                     p_cupo integer default null) returns uuid
  language plpgsql volatile security definer set search_path = ''
as $$
declare v_tenant uuid := (select tenant_id from public.periodos where id = p_periodo); v_id uuid;
begin
  perform private.exigir_admin(v_tenant);
  if p_id is null then
    insert into public.grupos (tenant_id, periodo_id, nombre, turno, cupo)
    values (v_tenant, p_periodo, btrim(p_nombre), p_turno, p_cupo) returning id into v_id;
  else
    if p_cupo is not null and p_cupo < (select count(*) from public.matriculas where grupo_id = p_id and estado = 'activa') then
      raise exception 'CUPO_MENOR_QUE_ALUMNOS' using errcode = 'P0001';
    end if;
    update public.grupos set nombre = btrim(p_nombre), turno = p_turno, cupo = p_cupo
    where id = p_id and periodo_id = p_periodo returning id into v_id;
    if v_id is null then
      raise exception 'NO_EXISTE' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
exception when unique_violation then
  raise exception 'NOMBRE_REPETIDO' using errcode = 'P0001';
end;
$$;

create function public.eliminar_grupo(p_grupo uuid) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare v_tenant uuid := (select tenant_id from public.grupos where id = p_grupo);
begin
  perform private.exigir_admin(v_tenant);
  if exists (select 1 from public.matriculas where grupo_id = p_grupo and estado = 'activa') then
    raise exception 'TIENE_ALUMNOS_ACTIVOS' using errcode = 'P0001';
  end if;
  delete from public.grupos where id = p_grupo;
end;
$$;

create function public.curso_en_grupo(p_grupo uuid, p_curso uuid, p_poner boolean) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare v_tenant uuid := (select tenant_id from public.grupos where id = p_grupo);
        a uuid;
begin
  perform private.exigir_admin(v_tenant);
  if p_poner then
    if not exists (select 1 from public.cursos c where c.id = p_curso and c.tenant_id = v_tenant and c.eliminado_en is null) then
      raise exception 'NO_EXISTE' using errcode = 'P0002';
    end if;
    insert into public.grupo_cursos (tenant_id, grupo_id, curso_id) values (v_tenant, p_grupo, p_curso)
    on conflict do nothing;
    for a in select m.autorizado_id from public.matriculas m where m.grupo_id = p_grupo and m.estado = 'activa' loop
      perform private.sincronizar_inscripciones(a);
    end loop;
  else
    delete from public.grupo_cursos where grupo_id = p_grupo and curso_id = p_curso;
  end if;
end;
$$;

create function public.guardar_horario(p_grupo uuid, p_curso uuid, p_id uuid, p_dia smallint, p_inicio time,
                                       p_fin time, p_lugar text default null) returns uuid
  language plpgsql volatile security definer set search_path = ''
as $$
declare v_tenant uuid := (select tenant_id from public.grupos where id = p_grupo); v_id uuid;
begin
  perform private.exigir_admin(v_tenant);
  if not exists (select 1 from public.grupo_cursos where grupo_id = p_grupo and curso_id = p_curso) then
    raise exception 'CURSO_FUERA_DEL_GRUPO' using errcode = 'P0001';
  end if;
  -- Un grupo no puede tener dos clases a la misma hora.
  if exists (select 1 from public.horarios h
             where h.grupo_id = p_grupo and h.dia = p_dia and h.id is distinct from p_id
               and h.hora_inicio < p_fin and p_inicio < h.hora_fin) then
    raise exception 'CHOQUE_DE_HORARIO' using errcode = 'P0001';
  end if;
  if p_id is null then
    insert into public.horarios (tenant_id, grupo_id, curso_id, dia, hora_inicio, hora_fin, lugar)
    values (v_tenant, p_grupo, p_curso, p_dia, p_inicio, p_fin, nullif(btrim(p_lugar), '')) returning id into v_id;
  else
    update public.horarios set curso_id = p_curso, dia = p_dia, hora_inicio = p_inicio, hora_fin = p_fin,
                               lugar = nullif(btrim(p_lugar), '')
    where id = p_id and grupo_id = p_grupo returning id into v_id;
    if v_id is null then
      raise exception 'NO_EXISTE' using errcode = 'P0002';
    end if;
  end if;
  return v_id;
end;
$$;

create function public.eliminar_horario(p_horario uuid) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
begin
  perform private.exigir_admin((select tenant_id from public.horarios where id = p_horario));
  delete from public.horarios where id = p_horario;
end;
$$;

-- Docente a cargo (p_grupo nulo = de todo el curso).
create function public.docente_a_cargo(p_curso uuid, p_grupo uuid, p_usuario text, p_poner boolean) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare v_tenant uuid := (select tenant_id from public.cursos where id = p_curso);
begin
  perform private.exigir_admin(v_tenant);
  if p_poner then
    if not exists (select 1 from public.membresias m where m.tenant_id = v_tenant and m.usuario_id = p_usuario
                   and m.rol in ('docente', 'admin')) then
      raise exception 'NO_ES_DOCENTE' using errcode = 'P0001';
    end if;
    insert into public.docentes_a_cargo (tenant_id, curso_id, grupo_id, usuario_id)
    values (v_tenant, p_curso, p_grupo, p_usuario) on conflict do nothing;
  else
    delete from public.docentes_a_cargo
    where curso_id = p_curso and grupo_id is not distinct from p_grupo and usuario_id = p_usuario;
  end if;
end;
$$;

create function public.matricular(p_grupo uuid, p_autorizado uuid) returns uuid
  language plpgsql volatile security definer set search_path = ''
as $$
declare g public.grupos; v_id uuid;
begin
  select * into g from public.grupos where id = p_grupo for update;
  perform private.exigir_admin(g.tenant_id);
  if not exists (select 1 from public.alumnos_autorizados a where a.id = p_autorizado and a.tenant_id = g.tenant_id) then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  if exists (select 1 from public.matriculas m
             where m.autorizado_id = p_autorizado and m.periodo_id = g.periodo_id and m.estado = 'activa') then
    raise exception 'YA_MATRICULADO' using errcode = 'P0001';
  end if;
  if g.cupo is not null and (select count(*) from public.matriculas m where m.grupo_id = p_grupo and m.estado = 'activa') >= g.cupo then
    raise exception 'GRUPO_LLENO' using errcode = 'P0001';
  end if;
  insert into public.matriculas (tenant_id, autorizado_id, grupo_id, periodo_id, creado_por)
  values (g.tenant_id, p_autorizado, p_grupo, g.periodo_id, (select auth.uid())) returning id into v_id;
  perform private.sincronizar_inscripciones(p_autorizado);
  return v_id;
end;
$$;

create function public.retirar_matricula(p_matricula uuid) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare m public.matriculas;
begin
  select * into m from public.matriculas where id = p_matricula;
  perform private.exigir_admin(m.tenant_id);
  if m.estado <> 'activa' then
    raise exception 'MATRICULA_CERRADA' using errcode = 'P0001';
  end if;
  update public.matriculas set estado = 'retirada', hasta = private.hoy() where id = p_matricula;
end;
$$;

-- Traslado a otro grupo del MISMO periodo (p. ej. de mañana a tarde).
-- El avance y las notas se quedan: viven en inscripciones, no en el grupo.
create function public.trasladar(p_matricula uuid, p_grupo_destino uuid) returns uuid
  language plpgsql volatile security definer set search_path = ''
as $$
declare m public.matriculas; g public.grupos; v_id uuid;
begin
  select * into m from public.matriculas where id = p_matricula for update;
  perform private.exigir_admin(m.tenant_id);
  select * into g from public.grupos where id = p_grupo_destino for update;
  if m.estado <> 'activa' then
    raise exception 'MATRICULA_CERRADA' using errcode = 'P0001';
  end if;
  if g.id is null or g.periodo_id <> m.periodo_id then
    raise exception 'TRASLADO_OTRO_PERIODO' using errcode = 'P0001';
  end if;
  if g.id = m.grupo_id then
    raise exception 'MISMO_GRUPO' using errcode = 'P0001';
  end if;
  if g.cupo is not null and (select count(*) from public.matriculas x where x.grupo_id = g.id and x.estado = 'activa') >= g.cupo then
    raise exception 'GRUPO_LLENO' using errcode = 'P0001';
  end if;
  -- Primero se cierra la actual (índice de una activa por periodo).
  update public.matriculas set estado = 'retirada', hasta = private.hoy() where id = p_matricula;
  insert into public.matriculas (tenant_id, autorizado_id, grupo_id, periodo_id, creado_por)
  values (m.tenant_id, m.autorizado_id, g.id, g.periodo_id, (select auth.uid())) returning id into v_id;
  update public.matriculas set estado = 'trasladada', trasladada_a = v_id where id = p_matricula;
  perform private.sincronizar_inscripciones(m.autorizado_id);
  return v_id;
end;
$$;

create function public.asignar_curso_alumno(p_autorizado uuid, p_curso uuid, p_periodo uuid, p_tipo text) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare v_tenant uuid := (select tenant_id from public.periodos where id = p_periodo);
begin
  perform private.exigir_admin(v_tenant);
  if not exists (select 1 from public.alumnos_autorizados a where a.id = p_autorizado and a.tenant_id = v_tenant) then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  if p_tipo is null then
    delete from public.asignaciones_curso where autorizado_id = p_autorizado and curso_id = p_curso and periodo_id = p_periodo;
  elsif p_tipo in ('extra', 'retiro') then
    insert into public.asignaciones_curso (tenant_id, autorizado_id, curso_id, periodo_id, tipo)
    values (v_tenant, p_autorizado, p_curso, p_periodo, p_tipo)
    on conflict (autorizado_id, curso_id, periodo_id) do update set tipo = excluded.tipo;
  else
    raise exception 'RESPUESTA_INVALIDA: tipo extra o retiro' using errcode = '22023';
  end if;
  perform private.sincronizar_inscripciones(p_autorizado);
end;
$$;

-- ---------------------------------------------------------------------
-- Lecturas
-- ---------------------------------------------------------------------
create function private.nombre_de(p_usuario text) returns text
  language sql stable security definer set search_path = ''
as $$ select nullif(btrim(p.nombre), '') from public.perfiles p where p.usuario_id = p_usuario $$;
revoke all on function private.nombre_de(text) from public;

-- Todo lo de la matrícula de la academia, para el gestor (admin y docente).
create function public.estructura_matricula(p_tenant uuid) returns jsonb
  language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.tengo_rol(p_tenant, array['admin', 'docente']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  return jsonb_build_object(
    'matricula_por_grupos', (select t.matricula_por_grupos from public.tenants t where t.id = p_tenant),
    'hoy', private.hoy(),
    'periodos', coalesce((
      select jsonb_agg(jsonb_build_object(
        'id', p.id, 'nombre', p.nombre, 'inicio', p.inicio, 'fin', p.fin, 'plan_id', p.plan_id,
        'plan', (select pl.nombre from public.planes pl where pl.id = p.plan_id),
        'vigente', private.hoy() between p.inicio and p.fin,
        'grupos', coalesce((
          select jsonb_agg(jsonb_build_object(
            'id', g.id, 'nombre', g.nombre, 'turno', g.turno, 'cupo', g.cupo,
            'alumnos', (select count(*) from public.matriculas m where m.grupo_id = g.id and m.estado = 'activa'),
            'cursos', coalesce((
              select jsonb_agg(jsonb_build_object(
                'curso_id', c.id, 'titulo', c.titulo,
                'docentes', coalesce((select jsonb_agg(jsonb_build_object('usuario_id', d.usuario_id,
                                                                          'nombre', coalesce(private.nombre_de(d.usuario_id), 'Docente')))
                                      from public.docentes_a_cargo d
                                      where d.curso_id = c.id and (d.grupo_id = g.id or d.grupo_id is null)), '[]'::jsonb),
                'horarios', coalesce((select jsonb_agg(jsonb_build_object('id', h.id, 'dia', h.dia,
                                                                          'inicio', to_char(h.hora_inicio, 'HH24:MI'),
                                                                          'fin', to_char(h.hora_fin, 'HH24:MI'),
                                                                          'lugar', h.lugar)
                                                       order by h.dia, h.hora_inicio)
                                      from public.horarios h where h.grupo_id = g.id and h.curso_id = c.id), '[]'::jsonb))
                order by c.titulo)
              from public.grupo_cursos gc join public.cursos c on c.id = gc.curso_id
              where gc.grupo_id = g.id), '[]'::jsonb))
            order by g.nombre)
          from public.grupos g where g.periodo_id = p.id), '[]'::jsonb))
        order by p.inicio desc)
      from public.periodos p where p.tenant_id = p_tenant), '[]'::jsonb)
  );
end;
$$;

-- Gestor de alumnos: búsqueda (nombre, correo o código; sin tildes y con
-- errores de tipeo) y filtros (periodo, grupo, curso, estado de acceso,
-- sin grupo). Solo admin.
create function public.buscar_alumnos(p_tenant uuid, p_texto text default null, p_periodo uuid default null,
                                      p_grupo uuid default null, p_curso uuid default null,
                                      p_acceso text default null, p_sin_grupo boolean default false)
  returns jsonb
  language plpgsql stable security definer set search_path = ''
as $$
begin
  perform private.exigir_admin(p_tenant);
  return coalesce((
    with base as (
      select a.*, (select jsonb_build_object('matricula_id', m.id, 'grupo_id', g.id, 'grupo', g.nombre, 'turno', g.turno,
                                             'periodo_id', p.id, 'periodo', p.nombre)
                     from public.matriculas m join public.grupos g on g.id = m.grupo_id
                     join public.periodos p on p.id = m.periodo_id
                    where m.autorizado_id = a.id and m.estado = 'activa'
                      and (p_periodo is null or m.periodo_id = p_periodo)
                    order by p.inicio desc limit 1) as matricula,
             x.estado as acceso, x.vence
      from public.alumnos_autorizados a
      join public.autorizados_de(p_tenant) x on x.id = a.id
      where a.tenant_id = p_tenant
    )
    select jsonb_agg(jsonb_build_object(
             'id', b.id, 'codigo', b.codigo, 'nombre', b.nombre, 'email', b.email, 'acceso', b.acceso, 'vence', b.vence,
             'cuenta_creada', b.usuario_id is not null, 'matricula', b.matricula)
           order by private.parecido(b.nombre, coalesce(p_texto, '')) desc, b.nombre)
    from (select * from base
          where (p_texto is null or private.coincide(concat_ws(' ', nombre, email, codigo, matricula ->> 'grupo'), p_texto))
            and (p_grupo is null or (matricula ->> 'grupo_id')::uuid = p_grupo)
            -- "sin grupo": sin matrícula activa (en el periodo, si se eligió uno)
            and (not p_sin_grupo or matricula is null)
            -- con periodo elegido (y sin "sin grupo"): solo los matriculados en él
            and (p_periodo is null or p_sin_grupo or matricula is not null)
            and (p_acceso is null or acceso = p_acceso)
            and (p_curso is null or (usuario_id is not null
                 and p_curso in (select private.cursos_asignados(p_tenant, usuario_id))))
          limit 500) b), '[]'::jsonb);
end;
$$;

-- Lo que le toca al alumno que llama: periodo, grupo, cursos y docentes.
create function public.mi_matricula(p_tenant uuid) returns jsonb
  language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'periodo', p.nombre, 'inicio', p.inicio, 'fin', p.fin, 'grupo', g.nombre, 'turno', g.turno) order by p.inicio),
         '[]'::jsonb)
  from public.alumnos_autorizados a
  join public.matriculas m on m.autorizado_id = a.id and m.estado = 'activa'
  join public.grupos g on g.id = m.grupo_id
  join public.periodos p on p.id = m.periodo_id
  where a.tenant_id = p_tenant and a.usuario_id = (select auth.uid()) and private.hoy() <= p.fin
$$;

-- Calendario: las clases (horarios semanales) entre dos fechas.
--   * alumno: las de su grupo en cada periodo (sin los cursos retirados);
--   * docente: las de los cursos que dicta (a cargo o autor);
--   * admin: todas las de la academia (o de un grupo con p_grupo).
create function public.calendario(p_tenant uuid, p_desde date, p_hasta date, p_grupo uuid default null)
  returns jsonb
  language plpgsql stable security definer set search_path = ''
as $$
declare
  v_uid text := (select auth.uid());
  v_admin boolean := private.tengo_rol(p_tenant, array['admin']);
  v_docente boolean := private.tengo_rol(p_tenant, array['docente']);
begin
  if p_hasta < p_desde or p_hasta - p_desde > 62 then
    raise exception 'RESPUESTA_INVALIDA: hasta 62 días' using errcode = '22023';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_build_object(
             'fecha', d::date, 'inicio', to_char(h.hora_inicio, 'HH24:MI'), 'fin', to_char(h.hora_fin, 'HH24:MI'),
             'curso_id', c.id, 'curso', c.titulo, 'grupo', g.nombre, 'turno', g.turno, 'lugar', h.lugar,
             'docentes', coalesce((select jsonb_agg(distinct coalesce(private.nombre_de(x.usuario_id), 'Docente'))
                                   from public.docentes_a_cargo x
                                   where x.curso_id = c.id and (x.grupo_id = g.id or x.grupo_id is null)), '[]'::jsonb))
           order by d, h.hora_inicio)
    from public.horarios h
    join public.grupos g on g.id = h.grupo_id
    join public.periodos p on p.id = g.periodo_id
    join public.cursos c on c.id = h.curso_id
    cross join generate_series(greatest(p_desde, p.inicio), least(p_hasta, p.fin), interval '1 day') d
    where h.tenant_id = p_tenant
      and extract(isodow from d) = h.dia
      and (p_grupo is null or g.id = p_grupo)
      and (
        v_admin
        or (v_docente and (c.docente_id = v_uid or exists (
              select 1 from public.docentes_a_cargo x
              where x.curso_id = c.id and x.usuario_id = v_uid and (x.grupo_id is null or x.grupo_id = g.id))))
        or exists (
              select 1 from public.alumnos_autorizados a
              join public.matriculas m on m.autorizado_id = a.id and m.grupo_id = g.id
              where a.tenant_id = p_tenant and a.usuario_id = v_uid and a.revocado_en is null
                and m.desde <= d::date and (m.hasta is null or m.hasta > d::date)
                and not exists (select 1 from public.asignaciones_curso r
                                where r.autorizado_id = a.id and r.curso_id = c.id and r.periodo_id = p.id
                                  and r.tipo = 'retiro'))
      )), '[]'::jsonb);
end;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.usar_matricula_por_grupos(uuid, boolean)',
    'public.guardar_periodo(uuid, uuid, text, date, date, uuid)',
    'public.eliminar_periodo(uuid)',
    'public.guardar_grupo(uuid, uuid, text, text, integer)',
    'public.eliminar_grupo(uuid)',
    'public.curso_en_grupo(uuid, uuid, boolean)',
    'public.guardar_horario(uuid, uuid, uuid, smallint, time, time, text)',
    'public.eliminar_horario(uuid)',
    'public.docente_a_cargo(uuid, uuid, text, boolean)',
    'public.matricular(uuid, uuid)',
    'public.retirar_matricula(uuid)',
    'public.trasladar(uuid, uuid)',
    'public.asignar_curso_alumno(uuid, uuid, uuid, text)',
    'public.estructura_matricula(uuid)',
    'public.buscar_alumnos(uuid, text, uuid, uuid, uuid, text, boolean)',
    'public.mi_matricula(uuid)',
    'public.calendario(uuid, date, date, uuid)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
revoke all on function private.exigir_admin(uuid) from public;
revoke all on function private.nombre_de(text) from public;
