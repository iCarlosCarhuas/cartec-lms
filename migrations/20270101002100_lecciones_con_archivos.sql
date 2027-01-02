-- =====================================================================
-- La lección es la clase: se arma con sus archivos, agrupados para el
-- alumno en categorías:
--   video          → video de la clase
--   material       → material principal (teoría, diapositivas)
--   practica       → ejercicios y práctica
--   fuentes        → fuentes y bibliografía
--   complementario → material complementario
-- Una lección puede no tener texto (tipo 'archivo': su contenido son sus
-- archivos). Y un archivo ya subido se puede mover a otra lección o
-- cambiar de categoría sin volver a subirlo.
-- =====================================================================

alter table public.materiales drop constraint materiales_seccion_check;
alter table public.materiales
  add constraint materiales_seccion_check
  check (seccion in ('material', 'practica', 'video', 'fuentes', 'complementario'));

create or replace function public.registrar_material_en(p_curso uuid, p_modulo uuid, p_leccion uuid, p_titulo text,
                                                        p_nombre_archivo text, p_tipo_mime text, p_tamano_bytes bigint,
                                                        p_seccion text)
  returns table (material_id uuid, clave_s3 text, categoria text)
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  r record;
begin
  if p_seccion not in ('material', 'practica', 'video', 'fuentes', 'complementario') then
    raise exception 'RESPUESTA_INVALIDA: sección desconocida' using errcode = '22023';
  end if;
  select * into r from public.registrar_material_en(p_curso, p_modulo, p_leccion, p_titulo, p_nombre_archivo,
                                                    p_tipo_mime, p_tamano_bytes);
  if p_seccion <> 'material' then
    update public.materiales set seccion = p_seccion where id = r.material_id;
  end if;
  return query select r.material_id, r.clave_s3, r.categoria;
end;
$$;

-- Mover un archivo (a todo el curso, a un módulo o a una lección del
-- MISMO curso) y/o cambiar su categoría. No toca S3: la clave no cambia.
create function public.reubicar_material(p_material uuid, p_modulo uuid, p_leccion uuid, p_seccion text)
  returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_curso uuid;
begin
  select curso_id into v_curso from public.materiales where id = p_material;
  if v_curso is null then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  if not private.gestiona_curso(v_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if p_modulo is not null and p_leccion is not null then
    raise exception 'RESPUESTA_INVALIDA: un módulo o una lección, no ambos' using errcode = '22023';
  end if;
  if p_seccion not in ('material', 'practica', 'video', 'fuentes', 'complementario') then
    raise exception 'RESPUESTA_INVALIDA: sección desconocida' using errcode = '22023';
  end if;
  if p_modulo is not null and not exists (select 1 from public.modulos where id = p_modulo and curso_id = v_curso) then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  if p_leccion is not null and not exists (
       select 1 from public.lecciones l join public.modulos m on m.id = l.modulo_id
       where l.id = p_leccion and m.curso_id = v_curso) then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  update public.materiales
  set modulo_id = p_modulo, leccion_id = p_leccion, seccion = p_seccion
  where id = p_material;
end;
$$;
revoke all on function public.reubicar_material(uuid, uuid, uuid, text) from public;
grant execute on function public.reubicar_material(uuid, uuid, uuid, text) to authenticated;
