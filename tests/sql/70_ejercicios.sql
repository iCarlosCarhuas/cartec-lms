-- Práctica y Refuerzo: originales, variantes en borrador, clave oculta.
\set ON_ERROR_STOP 1

reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
do $$
declare
  v_curso uuid := (select id from public.cursos where titulo like 'Cinemática%');
  v_ops jsonb := '[{"letra":"A","texto":"10 m"},{"letra":"B","texto":"20 m"},{"letra":"C","texto":"45 m"},{"letra":"D","texto":"80 m"},{"letra":"E","texto":"125 m"}]';
  v_o uuid; v_a uuid; v_b uuid;
begin
  v_o := public.crear_ejercicio(v_curso, 'Se suelta una piedra desde el reposo. ¿Qué altura cae en 3 s? (g = 10 m/s²)',
                                'basico', v_ops, 'C', 'h = g t² / 2 = 10 · 9 / 2 = 45 m', 'Práctica CEPRE, semana 3');
  v_a := public.crear_variante(v_o, 'Se suelta una piedra desde el reposo. ¿Qué altura cae en 4 s? (g = 10 m/s²)',
                               'basico', v_ops, 'D', 'h = 10 · 16 / 2 = 80 m', 'ia');
  v_b := public.crear_variante(v_o, '¿Y en 1 s?', 'basico', v_ops, 'a', 'h = 5 m... (no está; solo prueba)');
  insert into pruebas.memo values ('ej_original', v_o), ('ej_a', v_a), ('ej_b', v_b);
  assert (select string_agg(coalesce(x ->> 'variante', '-'), '' order by ord)
          from jsonb_array_elements(public.ejercicios_del_curso(v_curso)) with ordinality t(x, ord)) = '-ab', 'letras en orden';
  assert (select count(distinct x ->> 'numero') from jsonb_array_elements(public.ejercicios_del_curso(v_curso)) x) = 1, 'mismo número que su original';
  assert (public.ejercicios_del_curso(v_curso) -> 1 ->> 'estado') = 'borrador', 'la variante nace en borrador';
  assert jsonb_array_length(public.ejercicios_del_curso(v_curso)) = 3, 'el docente ve todo';
  assert (public.ejercicios_del_curso(v_curso) -> 0 ->> 'fuente') = 'Práctica CEPRE, semana 3', 'fuente en el original';
  assert (public.ejercicios_del_curso(v_curso) -> 1 ->> 'variante') = 'a', 'orden: original y luego sus variantes';
  perform public.publicar_ejercicio(v_a);
end $$;
select pruebas.espera_error($q$select public.crear_variante((select valor::uuid from pruebas.memo where clave='ej_a'), 'x x x', 'basico', '[]', 'A', 'x x x')$q$, 'NO_EXISTE');
select pruebas.espera_error($q$select public.crear_ejercicio((select id from public.cursos where titulo like 'Cinemática%'), 'Sin opciones', 'basico', '[{"letra":"A","texto":"1"}]', 'A', 'sol')$q$, 'cinco alternativas');
-- Sin cupo (lo de fábrica) no se llama a ninguna IA.
select pruebas.espera_error($q$select public.reservar_generacion_ia((select valor::uuid from pruebas.memo where clave='ej_original'), 2)$q$, 'IA_NO_ACTIVADA');

-- El alumno inscrito: solo lo publicado (original + 12a), sin clave ni solución ni fuente.
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$
declare v jsonb := public.ejercicios_del_curso((select id from public.cursos where titulo like 'Cinemática%'));
begin
  assert jsonb_array_length(v) = 2, 'no ve la variante en borrador';
  assert not (v::text like '%"clave"%') and not (v::text like '%"solucion"%') and not (v::text like '%CEPRE%'), 'nada de clave, solución ni fuente';
  assert (public.revisar_ejercicio((select valor::uuid from pruebas.memo where clave='ej_a'), 'd') ->> 'correcta')::boolean, 'acierta la 12a';
  assert public.revisar_ejercicio((select valor::uuid from pruebas.memo where clave='ej_a'), 'A') ->> 'solucion' like 'h = 10%', 'recibe la solución al responder';
end $$;
select pruebas.espera_error($q$select public.revisar_ejercicio((select valor::uuid from pruebas.memo where clave='ej_b'), 'A')$q$, 'NO_EXISTE');
select pruebas.espera_error($q$select * from public.ejercicio_claves$q$, 'permission denied');
select pruebas.espera_error($q$select public.publicar_ejercicio((select valor::uuid from pruebas.memo where clave='ej_b'))$q$, 'NO_AUTORIZADO');

-- Otra academia ni lo ve.
reset role; set request.jwt.claims = '{"sub":"docente-otra"}'; set role authenticated;
select pruebas.espera_error($q$select public.ejercicios_del_curso((select id from public.cursos where titulo like 'Cinemática%'))$q$, 'NO_AUTORIZADO');

-- Cupo: con 3 al mes, pedir 2 y luego 2 se corta en el segundo.
reset role; insert into private.cupo_ia select tenant_id, 3 from public.cursos where titulo like 'Cinemática%';
set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
do $$ begin
  assert public.reservar_generacion_ia((select valor::uuid from pruebas.memo where clave='ej_original'), 2) = 1, 'queda 1';
end $$;
select pruebas.espera_error($q$select public.reservar_generacion_ia((select valor::uuid from pruebas.memo where clave='ej_original'), 2)$q$, 'CUPO_IA');

-- Se copia a una evaluación como pregunta con su clave.
do $$
declare v_ev uuid := (select e.id from public.evaluaciones e join public.cursos c on c.id = e.curso_id where c.titulo like 'Cinemática%' limit 1);
        v_p uuid;
begin
  v_p := public.agregar_ejercicio_a_evaluacion((select valor::uuid from pruebas.memo where clave='ej_a'), v_ev);
  assert (select count(*) from public.opciones where pregunta_id = v_p) = 5, 'cinco opciones';
  assert (select o.texto from public.opciones o join public.respuestas_correctas r on r.opcion_id = o.id where o.pregunta_id = v_p) = '80 m', 'con su clave';
end $$;

reset role;
\echo 'Pruebas de práctica y refuerzo pasaron'
