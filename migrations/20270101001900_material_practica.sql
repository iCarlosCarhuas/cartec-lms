-- =====================================================================
-- Documentos de PRÁCTICA: el docente sube el PDF, Word o imagen de su
-- práctica tal cual. Se guarda como material (mismo visor protegido,
-- marca de agua, registro de aperturas) pero aparece en "Práctica".
-- =====================================================================

alter table public.materiales
  add column seccion text not null default 'material' check (seccion in ('material', 'practica'));

create function public.registrar_material_en(p_curso uuid, p_modulo uuid, p_leccion uuid, p_titulo text,
                                             p_nombre_archivo text, p_tipo_mime text, p_tamano_bytes bigint,
                                             p_seccion text)
  returns table (material_id uuid, clave_s3 text, categoria text)
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  r record;
begin
  if p_seccion not in ('material', 'practica') then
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
revoke all on function public.registrar_material_en(uuid, uuid, uuid, text, text, text, bigint, text) from public;
grant execute on function public.registrar_material_en(uuid, uuid, uuid, text, text, text, bigint, text) to authenticated;
