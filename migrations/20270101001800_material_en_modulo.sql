-- =====================================================================
-- Materiales también a nivel de MÓDULO (antes: todo el curso o lección).
-- Si se borra el módulo, el material no se pierde: pasa a "todo el curso".
-- =====================================================================

alter table public.materiales
  add column modulo_id uuid,
  add constraint materiales_modulo_mismo_curso
    foreign key (curso_id, modulo_id) references public.modulos (curso_id, id) on delete set null (modulo_id),
  add constraint materiales_un_solo_lugar check (num_nonnulls(modulo_id, leccion_id) <= 1);
create index materiales_modulo_idx on public.materiales (curso_id, modulo_id) where modulo_id is not null;

-- Registrar en el curso, un módulo o una lección. Reusa las reglas de
-- registrar_material (permiso, tipo, tamaño, cuota y clave).
create function public.registrar_material_en(p_curso uuid, p_modulo uuid, p_leccion uuid, p_titulo text,
                                             p_nombre_archivo text, p_tipo_mime text, p_tamano_bytes bigint)
  returns table (material_id uuid, clave_s3 text, categoria text)
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  r record;
begin
  if p_modulo is not null and p_leccion is not null then
    raise exception 'RESPUESTA_INVALIDA: elige un módulo o una lección, no ambos' using errcode = '22023';
  end if;
  if p_modulo is not null and not exists (select 1 from public.modulos m where m.id = p_modulo and m.curso_id = p_curso) then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  select * into r from public.registrar_material(p_curso, p_leccion, p_titulo, p_nombre_archivo, p_tipo_mime, p_tamano_bytes);
  if p_modulo is not null then
    update public.materiales set modulo_id = p_modulo where id = r.material_id;
  end if;
  return query select r.material_id, r.clave_s3, r.categoria;
end;
$$;
revoke all on function public.registrar_material_en(uuid, uuid, uuid, text, text, text, bigint) from public;
grant execute on function public.registrar_material_en(uuid, uuid, uuid, text, text, text, bigint) to authenticated;
