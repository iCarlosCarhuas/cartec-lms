-- =====================================================================
-- Migración 3: aprendizaje (inscripciones, progreso, avance)
-- ---------------------------------------------------------------------
-- El % de avance NO se guarda: se calcula en la vista v_avance.
-- Guardarlo sería un dato derivado que se desincroniza (anomalía de
-- actualización). La vista también calcula "la siguiente lección".
-- =====================================================================

create table public.inscripciones (
  id        uuid primary key default gen_random_uuid(),
  tenant_id uuid not null,
  curso_id  uuid not null,
  alumno_id text not null default auth.uid() references public.perfiles (usuario_id),
  estado    text not null default 'activa' check (estado in ('activa', 'retirada')),
  creado_en timestamptz not null default now(),
  unique (curso_id, alumno_id),      -- un alumno se inscribe una sola vez por curso
  unique (curso_id, id),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id)
);
create index inscripciones_alumno_idx on public.inscripciones (alumno_id, estado);
create index inscripciones_tenant_curso_idx on public.inscripciones (tenant_id, curso_id);
create trigger inscripciones_heredar before insert or update of curso_id on public.inscripciones
  for each row execute function private.heredar_de_padre('cursos', 'curso_id');

create table public.progreso_lecciones (
  tenant_id      uuid not null,
  curso_id       uuid not null,
  inscripcion_id uuid not null,
  leccion_id     uuid not null,
  completada_en  timestamptz not null default now(),
  primary key (inscripcion_id, leccion_id),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id),
  -- Estas dos FKs comparten curso_id: la lección DEBE ser del curso
  -- en el que el alumno está inscrito. Sin triggers, sin código.
  foreign key (curso_id, inscripcion_id) references public.inscripciones (curso_id, id) on delete cascade,
  foreign key (curso_id, leccion_id) references public.lecciones (curso_id, id) on delete cascade
);
create index progreso_leccion_idx on public.progreso_lecciones (curso_id, leccion_id);
create index progreso_tenant_idx on public.progreso_lecciones (tenant_id, curso_id);
create index progreso_inscripcion_idx on public.progreso_lecciones (curso_id, inscripcion_id);
create trigger progreso_heredar before insert or update of inscripcion_id on public.progreso_lecciones
  for each row execute function private.heredar_de_padre('inscripciones', 'inscripcion_id', 'curso');

-- ---------------------------------------------------------------------
-- Auxiliares
-- ---------------------------------------------------------------------
create function private.mis_inscripciones_activas() returns setof uuid
  language sql stable security definer set search_path = ''
as $$
  select i.id from public.inscripciones i
  where i.alumno_id = (select auth.uid()) and i.estado = 'activa'
$$;

create function private.inscrito_en(p_curso uuid) returns boolean
  language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.inscripciones i
                 where i.curso_id = p_curso and i.alumno_id = (select auth.uid())
                   and i.estado = 'activa')
$$;

revoke all on function private.mis_inscripciones_activas() from public;
revoke all on function private.inscrito_en(uuid) from public;
grant execute on function private.mis_inscripciones_activas() to authenticated;
grant execute on function private.inscrito_en(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------
alter table public.inscripciones enable row level security;
create policy inscripciones_select on public.inscripciones for select to authenticated
  using (alumno_id = (select auth.uid()) or private.gestiona_curso(curso_id));
create policy inscripciones_insert on public.inscripciones for insert to authenticated
  with check (
    alumno_id = (select auth.uid())
    and private.curso_publicado(curso_id)
    and tenant_id in (select private.mis_tenants())
  );
create policy inscripciones_update on public.inscripciones for update to authenticated
  using (alumno_id = (select auth.uid()))
  with check (alumno_id = (select auth.uid()));
grant select on public.inscripciones to authenticated;
grant insert (curso_id), update (estado) on public.inscripciones to authenticated;

alter table public.progreso_lecciones enable row level security;
create policy progreso_select on public.progreso_lecciones for select to authenticated
  using (inscripcion_id in (select private.mis_inscripciones_activas())
         or private.gestiona_curso(curso_id));
create policy progreso_insert on public.progreso_lecciones for insert to authenticated
  with check (inscripcion_id in (select private.mis_inscripciones_activas()));
create policy progreso_delete on public.progreso_lecciones for delete to authenticated
  using (inscripcion_id in (select private.mis_inscripciones_activas()));
grant select, delete on public.progreso_lecciones to authenticated;
grant insert (inscripcion_id, leccion_id) on public.progreso_lecciones to authenticated;

-- Contenido de lecciones: solo inscritos (los docentes ya tienen su política).
create policy contenidos_inscritos_select on public.contenidos_leccion for select to authenticated
  using (private.inscrito_en(curso_id));

-- ---------------------------------------------------------------------
-- RPC con permisos del que llama (security invoker): RLS aplica igual.
-- Las usamos porque son idempotentes y devuelven un resultado claro.
-- ---------------------------------------------------------------------
create function public.inscribirme(p_curso uuid) returns uuid
  language plpgsql volatile security invoker set search_path = ''
as $$
declare v_id uuid;
begin
  insert into public.inscripciones (curso_id) values (p_curso)
  on conflict (curso_id, alumno_id) do update set estado = 'activa'
  returning id into v_id;
  return v_id;
end;
$$;

create function public.completar_leccion(p_leccion uuid) returns boolean
  language plpgsql volatile security invoker set search_path = ''
as $$
declare v_insc uuid;
begin
  select i.id into v_insc
  from public.lecciones l
  join public.inscripciones i on i.curso_id = l.curso_id
  where l.id = p_leccion
    and i.alumno_id = (select auth.uid())
    and i.estado = 'activa';
  if v_insc is null then
    raise exception 'NO_INSCRITO' using errcode = 'P0001';
  end if;

  insert into public.progreso_lecciones (inscripcion_id, leccion_id)
  values (v_insc, p_leccion)
  on conflict do nothing;
  return found;   -- true si era nueva
end;
$$;

revoke all on function public.inscribirme(uuid) from public;
revoke all on function public.completar_leccion(uuid) from public;
grant execute on function public.inscribirme(uuid) to authenticated;
grant execute on function public.completar_leccion(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- Vista "mi avance" (security_invoker: respeta RLS del que consulta y
-- además filtra por auth.uid(), para que un docente que también estudia
-- vea solo SUS cursos aquí; el avance de sus alumnos va en el reporte).
-- "Siguiente lección" = la primera no completada, en orden de
-- módulo y lección. La regla vive en UN solo lugar: aquí.
-- ---------------------------------------------------------------------
create view public.v_mi_avance with (security_invoker = true) as
select
  i.id        as inscripcion_id,
  i.tenant_id,
  i.curso_id,
  i.alumno_id,
  c.titulo    as curso_titulo,
  tot.total   as lecciones_total,
  hechas.n    as lecciones_completadas,
  case when tot.total = 0 then 0
       else round(100.0 * hechas.n / tot.total, 1) end as porcentaje,
  hechas.ultima as ultima_actividad,
  sig.id      as siguiente_leccion_id,
  sig.titulo  as siguiente_leccion_titulo
from public.inscripciones i
join public.cursos c on c.id = i.curso_id
cross join lateral (
  select count(*)::int as total from public.lecciones l where l.curso_id = i.curso_id
) tot
cross join lateral (
  select count(*)::int as n, max(p.completada_en) as ultima
  from public.progreso_lecciones p where p.inscripcion_id = i.id
) hechas
left join lateral (
  select l.id, l.titulo
  from public.lecciones l
  join public.modulos m on m.id = l.modulo_id
  where l.curso_id = i.curso_id
    and not exists (select 1 from public.progreso_lecciones p
                    where p.inscripcion_id = i.id and p.leccion_id = l.id)
  order by m.orden, l.orden
  limit 1
) sig on true
where i.estado = 'activa'
  and i.alumno_id = (select auth.uid());

grant select on public.v_mi_avance to authenticated;

-- Mi estado en UN curso: inscripción y lecciones completadas, en una
-- sola consulta (para la pantalla del curso).
create function public.mi_estado_en_curso(p_curso uuid)
  returns table (inscripcion_id uuid, lecciones_completadas uuid[])
  language sql stable security invoker set search_path = ''
as $$
  select i.id,
         array(select p.leccion_id from public.progreso_lecciones p where p.inscripcion_id = i.id)
  from public.inscripciones i
  where i.curso_id = p_curso and i.alumno_id = (select auth.uid()) and i.estado = 'activa'
$$;
revoke all on function public.mi_estado_en_curso(uuid) from public;
grant execute on function public.mi_estado_en_curso(uuid) to authenticated;
