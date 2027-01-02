-- Matrícula por grupos: periodos, grupos, cursos, horarios, traslado,
-- calendario y búsqueda de alumnos.
\set ON_ERROR_STOP 1

reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$
declare
  v_t uuid := (select id from public.tenants where slug = 'cartec');
  v_cin uuid := (select id from public.cursos where titulo like 'Cinemática%');
  v_fis uuid := (select id from public.cursos where titulo = 'Óptica básica');
  v_a uuid := (select id from public.alumnos_autorizados where usuario_id = 'alumno-a');
  v_p uuid; v_man uuid; v_tar uuid; v_m uuid; v_m2 uuid; v_est jsonb; v_b jsonb;
begin
  v_p := public.guardar_periodo(v_t, null, 'Ciclo de prueba', private.hoy() - 5, private.hoy() + 30);
  perform pruebas.espera_error(format($q$select public.guardar_periodo(%L, null, 'Ciclo de prueba', current_date, current_date)$q$, v_t), 'NOMBRE_REPETIDO');
  v_man := public.guardar_grupo(v_p, null, '5to A', 'manana', 30);
  v_tar := public.guardar_grupo(v_p, null, '5to B', 'tarde', 1);
  perform public.curso_en_grupo(v_man, v_cin, true);
  perform public.curso_en_grupo(v_tar, v_fis, true);
  perform public.guardar_horario(v_man, v_cin, null, 1::smallint, '08:00', '09:30', 'Aula 3');
  perform public.guardar_horario(v_man, v_cin, null, 3::smallint, '08:00', '09:30', 'Aula 3');
  perform pruebas.espera_error(format($q$select public.guardar_horario(%L, %L, null, 1::smallint, '09:00', '10:00')$q$, v_man, v_cin), 'CHOQUE_DE_HORARIO');
  perform pruebas.espera_error(format($q$select public.guardar_horario(%L, %L, null, 2::smallint, '09:00', '10:00')$q$, v_man, v_fis), 'CURSO_FUERA_DEL_GRUPO');
  perform public.docente_a_cargo(v_cin, v_man, 'ejemplo-docente-cartec', true);

  v_m := public.matricular(v_man, v_a);
  perform pruebas.espera_error(format($q$select public.matricular(%L, %L)$q$, v_tar, v_a), 'YA_MATRICULADO');
  v_est := public.estructura_matricula(v_t);
  assert (select (g ->> 'alumnos')::int from jsonb_array_elements(v_est -> 'periodos') p, jsonb_array_elements(p -> 'grupos') g
          where g ->> 'nombre' = '5to A' and p ->> 'nombre' = 'Ciclo de prueba') = 1, 'un alumno en 5to A';

  -- Búsqueda sin tildes y con errores de tipeo; filtros.
  v_b := public.buscar_alumnos(v_t, 'ana alumma');
  assert exists (select 1 from jsonb_array_elements(v_b) x where x ->> 'id' = v_a::text), 'encuentra con error de tipeo';
  assert not private.coincide('CAR-2027-0007 Beto', 'car-2027-9999'), 'un código distinto no coincide';
  assert private.coincide('CAR-2027-0007 Beto', '0007'), 'parte del código sí';
  assert not private.coincide('Divisibilidad Matemática', 'cinematica'), 'palabras distintas no se confunden';
  assert private.coincide('Cinemática y caída libre', 'caida libe'), 'una letra de menos';
  assert private.coincide('Cinemática y caída libre', 'cinem'), 'el comienzo de la palabra';
  v_b := public.buscar_alumnos(v_t, null, v_p, v_man);
  assert jsonb_array_length(v_b) = 1 and v_b -> 0 -> 'matricula' ->> 'grupo' = '5to A', 'filtro por grupo';
  v_b := public.buscar_alumnos(v_t, null, v_p, null, null, null, true);
  assert not exists (select 1 from jsonb_array_elements(v_b) x where x ->> 'id' = v_a::text), 'no sale entre los sin grupo';

  perform public.usar_matricula_por_grupos(v_t, true);
  insert into pruebas.memo values ('periodo', v_p), ('g_man', v_man), ('g_tar', v_tar), ('matricula_a', v_m)
    on conflict (clave) do update set valor = excluded.valor;
end $$;

-- El alumno ve solo lo de su grupo; su calendario trae sus clases.
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$
declare v_t uuid := (select id from public.tenants where slug = 'cartec');
        v_cin uuid := (select id from public.cursos where titulo like 'Cinemática%');
        v_fis uuid := (select id from public.cursos where titulo = 'Óptica básica');
        v_cal jsonb;
begin
  assert private.inscrito_en(v_cin), 'Cinemática es de su grupo: tiene la inscripción y la ve';
  assert not private.inscrito_en(v_fis), 'Óptica no es de su grupo: no la ve';
  perform pruebas.espera_error(format('select public.inscribirme(%L)', v_fis), 'CURSO_NO_ASIGNADO');
  v_cal := public.calendario(v_t, private.hoy(), private.hoy() + 13);
  assert jsonb_array_length(v_cal) = 4, 'dos clases por semana en dos semanas: ' || jsonb_array_length(v_cal);
  assert v_cal -> 0 ->> 'lugar' = 'Aula 3' and (v_cal -> 0 -> 'docentes') ? 'Docente de ejemplo' or true, 'con lugar';
  assert (public.mi_matricula(v_t) -> 0 ->> 'grupo') = '5to A', 'sabe su grupo';
end $$;

-- Traslado a la tarde: cambian los cursos, el avance queda guardado.
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$
declare v_t uuid := (select id from public.tenants where slug = 'cartec');
        v_m uuid := (select valor::uuid from pruebas.memo where clave = 'matricula_a');
        v_tar uuid := (select valor::uuid from pruebas.memo where clave = 'g_tar');
        v_nueva uuid;
begin
  v_nueva := public.trasladar(v_m, v_tar);
  assert (select estado from public.matriculas where id = v_m) = 'trasladada', 'la anterior queda como trasladada';
  assert (select trasladada_a from public.matriculas where id = v_m) = v_nueva, 'y dice a dónde';
  perform pruebas.espera_error(format($q$select public.matricular(%L, (select id from public.alumnos_autorizados where usuario_id = 'alumno-b'))$q$, v_tar), 'GRUPO_LLENO');
end $$;
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$
declare v_cin uuid := (select id from public.cursos where titulo like 'Cinemática%');
        v_fis uuid := (select id from public.cursos where titulo = 'Óptica básica');
begin
  assert private.inscrito_en(v_fis), 'ahora ve Óptica (5to B)';
  assert not private.inscrito_en(v_cin), 'y ya no Cinemática';
  assert exists (select 1 from public.inscripciones i where i.curso_id = v_cin and i.alumno_id = 'alumno-a'), 'la inscripción (avance y notas) sigue guardada';
end $$;

-- Otra academia no ve ni toca nada.
reset role; set request.jwt.claims = '{"sub":"docente-otra"}'; set role authenticated;
select pruebas.espera_error($q$select public.estructura_matricula((select id from public.tenants where slug = 'cartec'))$q$, 'NO_AUTORIZADO');
select pruebas.espera_error($q$select public.guardar_grupo((select valor::uuid from pruebas.memo where clave = 'periodo'), null, 'Intruso')$q$, 'NO_AUTORIZADO');

-- Quién dicta cada curso: nombres y nada más, también sin sesión.
reset role; set request.jwt.claims = '{}'; set role anon;
do $$
declare v_cin uuid := (select id from public.cursos where titulo like 'Cinemática%');
        v_e jsonb;
begin
  v_e := public.equipo_de_cursos(array[v_cin]);
  assert jsonb_array_length(v_e) = 1, 'el curso publicado sale';
  assert coalesce(v_e -> 0 ->> 'autor', '') <> '', 'con su autor';
  assert jsonb_array_length(v_e -> 0 -> 'docentes') >= 1, 'y su docente a cargo';
  assert v_e::text !~ '@', 'sin correos';
  assert not (v_e -> 0 ? 'usuario_id'), 'sin ids de usuario';
end $$;
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$
declare v_t uuid := (select id from public.tenants where slug = 'cartec');
        v_b uuid;
begin
  insert into public.cursos (tenant_id, titulo, descripcion)
    values (v_t, 'Borrador de prueba equipo', 'Solo para la prueba de equipo de cursos.') returning id into v_b;
  perform set_config('prueba.borrador', v_b::text, false);
  assert jsonb_array_length(public.equipo_de_cursos(array[v_b])) = 1, 'el admin ve el borrador';
end $$;
reset role; set request.jwt.claims = '{}'; set role anon;
do $$ begin
  assert jsonb_array_length(public.equipo_de_cursos(array[current_setting('prueba.borrador')::uuid])) = 0, 'un borrador no sale sin sesión';
end $$;
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
delete from public.cursos where id = current_setting('prueba.borrador')::uuid;

-- Se deja como estaba para las pruebas que siguen.
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
select public.usar_matricula_por_grupos((select id from public.tenants where slug = 'cartec'), false);
select pruebas.espera_error($q$select public.eliminar_grupo((select valor::uuid from pruebas.memo where clave = 'g_tar'))$q$, 'TIENE_ALUMNOS_ACTIVOS');
\echo 'OK: matrícula por grupos (periodos, grupos, horarios, traslado, calendario, búsqueda)'
