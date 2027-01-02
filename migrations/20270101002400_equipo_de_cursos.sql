-- Quién dicta cada curso: su autor (cursos.docente_id) y los docentes a
-- cargo (docentes_a_cargo, del curso en general o de un grupo).
--
-- Se lee en bloque para una lista de cursos (catálogo, panel, aula) y
-- devuelve SOLO nombres: nunca correo, teléfono ni id de usuario, porque
-- el catálogo es público. Un curso entra si quien pregunta puede verlo:
-- publicado (cualquiera, también sin sesión), o es su autor, o es admin
-- o docente de esa academia.

create function public.equipo_de_cursos(p_cursos uuid[]) returns jsonb
  language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(jsonb_build_object(
           'curso_id', c.id,
           'autor', coalesce(private.nombre_de(c.docente_id), 'Docente de la academia'),
           'docentes', coalesce((
             select jsonb_agg(n order by n)
               from (select distinct coalesce(private.nombre_de(d.usuario_id), 'Docente') as n
                       from public.docentes_a_cargo d
                      where d.curso_id = c.id) x), '[]'::jsonb)
         ) order by c.titulo), '[]'::jsonb)
    from public.cursos c
   where c.id = any (p_cursos[1:200])
     and (
       (c.estado = 'publicado' and c.eliminado_en is null)
       or c.docente_id = (select auth.uid())
       or private.tengo_rol(c.tenant_id, array['admin', 'docente'])
     )
$$;
revoke all on function public.equipo_de_cursos(uuid[]) from public;
grant execute on function public.equipo_de_cursos(uuid[]) to anon, authenticated;
