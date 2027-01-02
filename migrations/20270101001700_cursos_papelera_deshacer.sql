-- =====================================================================
-- Cursos: editar, despublicar, archivar, papelera y deshacer.
--
-- * "Eliminar" manda el curso a la PAPELERA (eliminado_en): deja de verse
--   en el catálogo, en Mis cursos y para los alumnos, pero se puede
--   restaurar tal cual. Borrar para siempre es otra acción, solo admin.
-- * Cada cambio (datos, estado, papelera) guarda la versión anterior en
--   cursos_historial. "Deshacer" vuelve a la última, en la base, así
--   funciona aunque recargues la página o lo haga otro dispositivo.
-- =====================================================================

alter table public.cursos
  add column eliminado_en  timestamptz,
  add column eliminado_por text;
grant select (eliminado_en) on public.cursos to authenticated;

-- ---------------------------------------------------------------------
-- Historial: una fila por cambio, con los valores de ANTES.
-- Sin permisos directos: solo lo tocan las funciones de aquí.
-- ---------------------------------------------------------------------
create table public.cursos_historial (
  id           bigint generated always as identity primary key,
  tenant_id    uuid not null,
  curso_id     uuid not null,
  accion       text not null check (accion in ('editar', 'estado', 'eliminar', 'restaurar')),
  titulo       text not null,
  descripcion  text not null,
  estado       text not null,
  categoria_id uuid,
  eliminado_en timestamptz,
  hecho_por    text,
  hecho_en     timestamptz not null default now(),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade
);
create index cursos_historial_curso_idx on public.cursos_historial (tenant_id, curso_id, id desc);
alter table public.cursos_historial enable row level security;

create function private.guardar_historial_curso() returns trigger
  language plpgsql security definer set search_path = ''
as $$
declare
  v_accion text;
begin
  -- Deshacer no crea historial nuevo (si no, deshacer dos veces rehace).
  if coalesce(current_setting('cartec.deshaciendo', true), '') = '1' then
    return new;
  end if;
  if old.eliminado_en is null and new.eliminado_en is not null then
    v_accion := 'eliminar';
  elsif old.eliminado_en is not null and new.eliminado_en is null then
    v_accion := 'restaurar';
  elsif old.estado is distinct from new.estado then
    v_accion := 'estado';
  elsif old.titulo is distinct from new.titulo or old.descripcion is distinct from new.descripcion
        or old.categoria_id is distinct from new.categoria_id then
    v_accion := 'editar';
  else
    return new;
  end if;
  insert into public.cursos_historial (tenant_id, curso_id, accion, titulo, descripcion, estado, categoria_id,
                                       eliminado_en, hecho_por)
  values (old.tenant_id, old.id, v_accion, old.titulo, old.descripcion, old.estado, old.categoria_id,
          old.eliminado_en, (select auth.uid()));
  -- Basta con los últimos 20 cambios por curso.
  delete from public.cursos_historial h
  where h.curso_id = old.id
    and h.id < (select min(x.id) from (select id from public.cursos_historial
                                       where curso_id = old.id order by id desc limit 20) x);
  return new;
end;
$$;
revoke all on function private.guardar_historial_curso() from public;

create trigger cursos_historial_cambios after update on public.cursos
  for each row execute function private.guardar_historial_curso();

-- ---------------------------------------------------------------------
-- Lo que está en la papelera no es público ni cuenta como publicado.
-- ---------------------------------------------------------------------
create or replace function private.curso_publicado(p_curso uuid) returns boolean
  language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.cursos c
                     where c.id = p_curso and c.estado = 'publicado' and c.eliminado_en is null) $$;

drop policy cursos_select_publicados on public.cursos;
create policy cursos_select_publicados on public.cursos for select to anon, authenticated
  using (estado = 'publicado' and eliminado_en is null);

create or replace function public.cursos_que_gestiono(p_tenant uuid)
  returns table (curso_id uuid, titulo text, descripcion text, estado text, categoria text,
                 modulos bigint, lecciones bigint, evaluaciones bigint, inscritos bigint,
                 actualizado_en timestamptz)
  language sql stable security invoker set search_path = ''
as $$
  select c.id, c.titulo, c.descripcion, c.estado, cat.nombre,
         (select count(*) from public.modulos mo where mo.curso_id = c.id),
         (select count(*) from public.lecciones l where l.curso_id = c.id),
         (select count(*) from public.evaluaciones e where e.curso_id = c.id),
         (select count(*) from public.inscripciones i where i.curso_id = c.id and i.estado = 'activa'),
         c.actualizado_en
  from public.cursos c
  left join public.categorias cat on cat.id = c.categoria_id
  where c.tenant_id = p_tenant and c.eliminado_en is null and private.gestiona_curso(c.id)
  order by c.actualizado_en desc, c.titulo
$$;

-- ---------------------------------------------------------------------
-- Acciones. Todas exigen gestionar el curso (dueño o admin).
-- ---------------------------------------------------------------------
create function private.exigir_gestion(p_curso uuid) returns public.cursos
  language plpgsql stable security definer set search_path = ''
as $$
declare
  v public.cursos;
begin
  select * into v from public.cursos where id = p_curso;
  if v.id is null then
    raise exception 'CURSO_NO_EXISTE' using errcode = 'P0002';
  end if;
  if not private.gestiona_curso(p_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  return v;
end;
$$;
revoke all on function private.exigir_gestion(uuid) from public;
grant execute on function private.exigir_gestion(uuid) to authenticated;

create function public.editar_curso(p_curso uuid, p_titulo text, p_descripcion text) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v public.cursos := private.exigir_gestion(p_curso);
begin
  if v.eliminado_en is not null then
    raise exception 'CURSO_EN_PAPELERA' using errcode = 'P0001';
  end if;
  update public.cursos set titulo = btrim(p_titulo), descripcion = btrim(coalesce(p_descripcion, ''))
  where id = p_curso;
end;
$$;

-- Despublicar (vuelve a borrador) o archivar. Publicar sigue por la API,
-- que revisa que tenga lecciones.
create function public.cambiar_estado_curso(p_curso uuid, p_estado text) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v public.cursos := private.exigir_gestion(p_curso);
begin
  if p_estado not in ('borrador', 'archivado') then
    raise exception 'RESPUESTA_INVALIDA' using errcode = '22023';
  end if;
  if v.eliminado_en is not null then
    raise exception 'CURSO_EN_PAPELERA' using errcode = 'P0001';
  end if;
  update public.cursos set estado = p_estado where id = p_curso;
end;
$$;

create function public.eliminar_curso(p_curso uuid) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v public.cursos := private.exigir_gestion(p_curso);
begin
  if v.eliminado_en is null then
    update public.cursos set eliminado_en = now(), eliminado_por = (select auth.uid()) where id = p_curso;
  end if;
end;
$$;

create function public.restaurar_curso(p_curso uuid) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v public.cursos := private.exigir_gestion(p_curso);
begin
  if v.eliminado_en is not null then
    update public.cursos set eliminado_en = null, eliminado_por = null where id = p_curso;
  end if;
end;
$$;

-- Vuelve el curso a como estaba antes del último cambio. Devuelve qué
-- se deshizo ('editar', 'estado', 'eliminar' o 'restaurar').
create function public.deshacer_cambio_curso(p_curso uuid) returns text
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v public.cursos := private.exigir_gestion(p_curso);
  h public.cursos_historial;
begin
  perform private.candado_curso(p_curso);
  select * into h from public.cursos_historial where curso_id = p_curso order by id desc limit 1;
  if h.id is null then
    raise exception 'SIN_CAMBIOS' using errcode = 'P0001';
  end if;
  perform set_config('cartec.deshaciendo', '1', true);
  update public.cursos
  set titulo = h.titulo, descripcion = h.descripcion, estado = h.estado, categoria_id = h.categoria_id,
      eliminado_en = h.eliminado_en,
      eliminado_por = case when h.eliminado_en is null then null else eliminado_por end
  where id = p_curso;
  perform set_config('cartec.deshaciendo', '', true);
  delete from public.cursos_historial where id = h.id;
  return h.accion;
end;
$$;

create function public.cursos_en_papelera(p_tenant uuid)
  returns table (curso_id uuid, titulo text, estado text, eliminado_en timestamptz, inscritos bigint)
  language sql stable security invoker set search_path = ''
as $$
  select c.id, c.titulo, c.estado, c.eliminado_en,
         (select count(*) from public.inscripciones i where i.curso_id = c.id)
  from public.cursos c
  where c.tenant_id = p_tenant and c.eliminado_en is not null and private.gestiona_curso(c.id)
  order by c.eliminado_en desc
$$;

-- Borrar para siempre: solo un admin, solo desde la papelera y solo si
-- nadie se inscribió nunca (las notas y certificados no se pierden).
create function public.eliminar_curso_definitivo(p_curso uuid) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v public.cursos := private.exigir_gestion(p_curso);
begin
  if not private.tengo_rol(v.tenant_id, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if v.eliminado_en is null then
    raise exception 'CURSO_FUERA_DE_PAPELERA' using errcode = 'P0001';
  end if;
  if exists (select 1 from public.inscripciones i where i.curso_id = p_curso) then
    raise exception 'CURSO_CON_ALUMNOS' using errcode = 'P0001';
  end if;
  delete from public.cursos where id = p_curso;
end;
$$;

revoke all on function public.editar_curso(uuid, text, text) from public;
revoke all on function public.cambiar_estado_curso(uuid, text) from public;
revoke all on function public.eliminar_curso(uuid) from public;
revoke all on function public.restaurar_curso(uuid) from public;
revoke all on function public.deshacer_cambio_curso(uuid) from public;
revoke all on function public.cursos_en_papelera(uuid) from public;
revoke all on function public.eliminar_curso_definitivo(uuid) from public;
grant execute on function public.editar_curso(uuid, text, text) to authenticated;
grant execute on function public.cambiar_estado_curso(uuid, text) to authenticated;
grant execute on function public.eliminar_curso(uuid) to authenticated;
grant execute on function public.restaurar_curso(uuid) to authenticated;
grant execute on function public.deshacer_cambio_curso(uuid) to authenticated;
grant execute on function public.cursos_en_papelera(uuid) to authenticated;
grant execute on function public.eliminar_curso_definitivo(uuid) to authenticated;
