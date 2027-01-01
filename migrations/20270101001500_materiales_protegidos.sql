-- =====================================================================
-- Materiales protegidos (PDF en mosaicos, video HLS cifrado).
--
-- La conversión la hace una Lambda aparte y guarda el resultado en S3
-- (manifest.json); la base no cambia de forma. Solo hace falta que la API
-- sepa si quien abre GESTIONA el curso: esa persona puede bajar el
-- original, el alumno nunca.
-- =====================================================================
create function public.gestiono_curso(p_curso uuid) returns boolean
  language sql stable security invoker set search_path = ''
as $$
  select coalesce(private.gestiona_curso(p_curso), false)
$$;
revoke all on function public.gestiono_curso(uuid) from public;
grant execute on function public.gestiono_curso(uuid) to authenticated;
