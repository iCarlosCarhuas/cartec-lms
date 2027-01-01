-- =====================================================================
-- Videos de YouTube y Vimeo en las lecciones.
--
-- Antes guardábamos una URL (con un check de dominios). Ahora guardamos
-- SOLO el proveedor y el ID del video, y la app arma el iframe con
-- dominios fijos (youtube-nocookie.com, player.vimeo.com).
--   * Normalización: "qué video es" es un dato atómico (proveedor, id);
--     la URL es una forma de mostrarlo y se deriva, no se guarda.
--   * Seguridad: nunca se guarda ni se muestra código embed pegado por
--     alguien (<iframe ...>, <script>): no hay HTML que inyectar (OWASP
--     A03) ni un dominio que un atacante pueda elegir (A10).
--   * Privacidad: si mañana cambia el dominio de "sin cookies", se cambia
--     en la app, sin tocar los datos.
-- =====================================================================

alter table public.contenidos_leccion
  add column video_proveedor text check (video_proveedor in ('youtube', 'vimeo')),
  add column video_id        text,
  -- Los dos juntos o ninguno, y cada ID con la forma de su proveedor.
  add constraint contenidos_video_completo check ((video_proveedor is null) = (video_id is null)),
  add constraint contenidos_video_id_valido check (
    video_proveedor is null
    or (video_proveedor = 'youtube' and video_id ~ '^[A-Za-z0-9_-]{11}$')
    or (video_proveedor = 'vimeo'   and video_id ~ '^[0-9]{1,12}$'));

-- Pasar lo que ya hubiera en url_video al nuevo formato.
update public.contenidos_leccion c
   set video_proveedor = v.proveedor, video_id = v.id
  from (select leccion_id,
               case when url_video ~ 'vimeo' then 'vimeo' else 'youtube' end as proveedor,
               coalesce(substring(url_video from '(?:embed/|youtu\.be/)([A-Za-z0-9_-]{11})'),
                        substring(url_video from 'video/([0-9]{1,12})')) as id
          from public.contenidos_leccion
         where url_video is not null) v
 where c.leccion_id = v.leccion_id and v.id is not null;

-- El permiso por columna de url_video se va con la columna.
alter table public.contenidos_leccion drop column url_video;
grant select (video_proveedor, video_id) on public.contenidos_leccion to authenticated;
grant insert (video_proveedor, video_id), update (video_proveedor, video_id) on public.contenidos_leccion to authenticated;

-- crear_leccion con el video ya separado (el backend lo extrae del enlace
-- que pega el docente; la base vuelve a validar con los checks de arriba).
drop function public.crear_leccion(uuid, text, text, integer, text, text);

create function public.crear_leccion(p_modulo uuid, p_titulo text, p_tipo text, p_duracion_min integer,
                                     p_cuerpo text, p_video_proveedor text, p_video_id text)
  returns uuid
  language plpgsql volatile security invoker set search_path = ''
as $$
declare
  v_curso uuid;
  v_id    uuid;
begin
  select curso_id into v_curso from public.modulos where id = p_modulo;  -- la RLS ya filtra
  if v_curso is null then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  if not private.gestiona_curso(v_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if p_tipo = 'video' and p_video_id is null then
    raise exception 'VIDEO_REQUERIDO' using errcode = 'P0001';
  end if;
  perform private.candado_curso(v_curso);
  insert into public.lecciones (modulo_id, titulo, tipo, duracion_min, orden)
  values (p_modulo, btrim(p_titulo), p_tipo, p_duracion_min,
          coalesce((select max(orden) from public.lecciones where modulo_id = p_modulo), 0) + 1)
  returning id into v_id;
  insert into public.contenidos_leccion (leccion_id, cuerpo, video_proveedor, video_id)
  values (v_id, coalesce(p_cuerpo, ''), p_video_proveedor, p_video_id);
  return v_id;
end;
$$;
revoke all on function public.crear_leccion(uuid, text, text, integer, text, text, text) from public;
grant execute on function public.crear_leccion(uuid, text, text, integer, text, text, text) to authenticated;
