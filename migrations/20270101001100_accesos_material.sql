-- =====================================================================
-- Migración 11: registro y límite de aperturas de materiales.
--
-- Los materiales de pago se copian fácil. Lo que sí se puede hacer sin
-- costo (ver docs/ARQUITECTURA.md, sección "Materiales protegidos"):
--   * Cada apertura pasa por esta función: queda registrada (quién, qué,
--     cuándo) y tiene un tope por persona, para detectar y frenar a quien
--     descarga todo para repartirlo.
--   * Devuelve el texto de la marca de agua (nombre y correo de quien
--     abre), tomado de la base y no del navegador: no se puede falsear.
-- El enlace firmado (que vence en minutos) lo arma la API solo si esta
-- función dijo que sí.
-- =====================================================================

create table public.accesos_material (
  id          bigint generated always as identity primary key,
  tenant_id   uuid not null,
  curso_id    uuid not null,
  material_id uuid not null references public.materiales (id) on delete cascade,
  usuario_id  text not null references public.perfiles (usuario_id) on delete cascade,
  abierto_en  timestamptz not null default now(),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade
);
-- El tope se cuenta por persona en la última hora; el reporte, por curso.
create index accesos_material_usuario_idx on public.accesos_material (usuario_id, abierto_en desc);
create index accesos_material_material_idx on public.accesos_material (material_id);
create index accesos_material_curso_idx on public.accesos_material (tenant_id, curso_id, abierto_en desc);

alter table public.accesos_material enable row level security;
-- Lo ven quienes gestionan el curso (docente a cargo, admin). Nadie
-- escribe directo: solo la función de abajo.
create policy accesos_material_select on public.accesos_material for select to authenticated
  using (private.gestiona_curso(curso_id));
grant select on public.accesos_material to authenticated;

-- Tope de aperturas por persona y hora (todas las de su cuenta).
create function private.max_aperturas_por_hora() returns integer
  language sql immutable set search_path = '' as $$ select 60 $$;

create function public.abrir_material(p_material uuid)
  returns table (marca text)
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_uid    text := (select auth.uid());
  v_m      record;
  v_nombre text;
  v_correo text;
begin
  if v_uid is null then
    raise exception 'SIN_SESION';
  end if;
  select m.id, m.tenant_id, m.curso_id into v_m
    from public.materiales m
   where m.id = p_material and m.estado = 'listo'
     and (private.inscrito_en(m.curso_id) or private.gestiona_curso(m.curso_id));
  if v_m.id is null then
    -- Mismo error si no existe o no te corresponde (no revela nada).
    raise exception 'NO_EXISTE';
  end if;
  if (select count(*) from public.accesos_material a
       where a.usuario_id = v_uid and a.abierto_en > now() - interval '1 hour') >= private.max_aperturas_por_hora() then
    raise exception 'DEMASIADAS_APERTURAS';
  end if;
  insert into public.accesos_material (tenant_id, curso_id, material_id, usuario_id)
    values (v_m.tenant_id, v_m.curso_id, v_m.id, v_uid);
  select p.nombre into v_nombre from public.perfiles p where p.usuario_id = v_uid;
  v_correo := private.mi_correo();
  return query select concat_ws(' · ', nullif(v_nombre, ''), nullif(v_correo, ''),
                                to_char(now() at time zone 'America/Lima', 'DD/MM/YYYY HH24:MI'));
end;
$$;
revoke all on function public.abrir_material(uuid) from public;
grant execute on function public.abrir_material(uuid) to authenticated;

-- Reporte para el docente o admin: quién abrió más materiales de un curso
-- en los últimos N días. Sirve para detectar a quien descarga todo.
create function public.aperturas_del_curso(p_curso uuid, p_dias integer default 7)
  returns table (usuario_id text, nombre text, aperturas bigint, materiales_distintos bigint, ultima timestamptz)
  language sql stable security definer set search_path = ''
as $$
  select a.usuario_id, p.nombre, count(*), count(distinct a.material_id), max(a.abierto_en)
    from public.accesos_material a
    join public.perfiles p on p.usuario_id = a.usuario_id
   where a.curso_id = p_curso
     and private.gestiona_curso(p_curso)
     and a.abierto_en > now() - make_interval(days => greatest(1, least(coalesce(p_dias, 7), 90)))
   group by a.usuario_id, p.nombre
   order by count(*) desc
   limit 200;
$$;
revoke all on function public.aperturas_del_curso(uuid, integer) from public;
grant execute on function public.aperturas_del_curso(uuid, integer) to authenticated;
