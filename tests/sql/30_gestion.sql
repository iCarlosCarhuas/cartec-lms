-- =====================================================================
-- Pruebas de las funciones de gestión (migración 7).
-- Corre después de 10_rls_y_reglas.sql: reutiliza sus personas.
-- =====================================================================
\set ON_ERROR_STOP on

-- 1. Contexto por rol ---------------------------------------------------
reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
do $$ begin
  assert (select roles from public.mi_contexto('cartec')) @> array['docente'], 'docente ve su rol';
  assert (select count(*) from public.cursos_que_gestiono((select id from public.tenants where slug='cartec'))) = 5,
         'docente gestiona sus 5 cursos (con borradores)';
end $$;

-- 2. Docente arma un curso nuevo completo ------------------------------
do $$
declare v_curso uuid; v_mod uuid; v_mod2 uuid; v_lec uuid; v_eval uuid;
begin
  insert into public.cursos (tenant_id, titulo, descripcion)
  values ((select id from public.tenants where slug='cartec'), 'Óptica geométrica', 'Luz y lentes')
  returning id into v_curso;
  v_mod := public.crear_modulo(v_curso, 'Reflexión');
  assert (select orden from public.modulos where id = v_mod) = 1, 'primer módulo con orden 1';
  v_mod2 := public.crear_modulo(v_curso, 'Refracción');
  assert (select orden from public.modulos where id = v_mod2) = 2, 'segundo módulo con orden 2';
  v_lec := public.crear_leccion(v_mod, 'Ley de la reflexión', 'texto', 10, '# Ángulos iguales', null, null);
  assert (select cuerpo from public.contenidos_leccion where leccion_id = v_lec) = '# Ángulos iguales', 'lección con contenido';
  v_eval := public.crear_evaluacion(v_curso, null, 'Examen final de óptica', 60, 3,
    '[{"enunciado":"¿El ángulo de incidencia es igual al de reflexión?","opciones":[{"texto":"Sí","correcta":true},{"texto":"No"}]},
      {"enunciado":"Elige los fenómenos de la luz","puntaje":2,"opciones":[{"texto":"Reflexión","correcta":true},{"texto":"Refracción","correcta":true},{"texto":"Fusión"}]}]');
  assert (select count(*) from public.preguntas where evaluacion_id = v_eval) = 2, '2 preguntas';
  assert (select count(*) from public.respuestas_correctas rc join public.preguntas p on p.id = rc.pregunta_id
          where p.evaluacion_id = v_eval) = 3, '3 claves';
  insert into pruebas.memo values ('curso_optica', v_curso::text), ('modulo_optica', v_mod::text);
end $$;

-- Una evaluación mal armada no deja NADA a medias (todo o nada)
select pruebas.espera_error($q$select public.crear_evaluacion((select valor::uuid from pruebas.memo where clave='curso_optica'),
  (select valor::uuid from pruebas.memo where clave='modulo_optica'), 'Mala', 60, 3,
  '[{"enunciado":"Sin respuesta correcta","opciones":[{"texto":"a"},{"texto":"b"}]}]')$q$, 'EVALUACION_INVALIDA');
select pruebas.espera_error($q$select public.crear_evaluacion((select valor::uuid from pruebas.memo where clave='curso_optica'),
  (select valor::uuid from pruebas.memo where clave='modulo_optica'), 'Una sola opción', 60, 3,
  '[{"enunciado":"Pregunta corta","opciones":[{"texto":"a","correcta":true}]}]')$q$, 'EVALUACION_INVALIDA');
-- Un curso tiene una sola evaluación final
select pruebas.espera_error($q$select public.crear_evaluacion((select valor::uuid from pruebas.memo where clave='curso_optica'),
  null, 'Otra final', 60, 3, '[{"enunciado":"Pregunta corta","opciones":[{"texto":"a","correcta":true},{"texto":"b"}]}]')$q$, 'FINAL_EXISTE');
do $$ begin
  assert (select count(*) from public.evaluaciones where titulo in ('Mala', 'Una sola opción')) = 0, 'rollback completo';
end $$;
-- Videos externos: solo proveedor + ID con la forma correcta (migración 9)
select pruebas.espera_error($q$select public.crear_leccion((select valor::uuid from pruebas.memo where clave='modulo_optica'),
  'Video raro', 'video', 5, '', 'youtube', '<iframe src=x>')$q$, 'contenidos_video_id_valido');
select pruebas.espera_error($q$select public.crear_leccion((select valor::uuid from pruebas.memo where clave='modulo_optica'),
  'Vimeo raro', 'video', 5, '', 'vimeo', 'abc')$q$, 'contenidos_video_id_valido');
select pruebas.espera_error($q$select public.crear_leccion((select valor::uuid from pruebas.memo where clave='modulo_optica'),
  'Otro sitio', 'video', 5, '', 'dailymotion', 'x7tgad0')$q$, 'check');
select pruebas.espera_error($q$select public.crear_leccion((select valor::uuid from pruebas.memo where clave='modulo_optica'),
  'Sin video', 'video', 5, '', null, null)$q$, 'VIDEO_REQUERIDO');
do $$
declare v_lec uuid;
begin
  v_lec := public.crear_leccion((select valor::uuid from pruebas.memo where clave='modulo_optica'),
    'Refracción en video', 'video', 7, '', 'youtube', 'dQw4w9WgXcQ');
  assert (select video_proveedor || ':' || video_id from public.contenidos_leccion where leccion_id = v_lec)
         = 'youtube:dQw4w9WgXcQ', 'se guarda solo proveedor e ID';
end $$;

-- Notas: el docente ve a sus alumnos
do $$ begin
  assert (select count(*) from public.notas_del_curso(
            (select id from public.cursos where titulo like 'Cinemática%'))) = 1, 'docente ve 1 alumno en física';
  assert (select aprobado from public.notas_del_curso(
            (select id from public.cursos where titulo like 'Cinemática%'))) is true, 'y que aprobó';
end $$;
-- Pero no es admin
select pruebas.espera_error($q$select * from public.miembros_institucion((select id from public.tenants where slug='cartec'))$q$, 'NO_AUTORIZADO');
select pruebas.espera_error($q$select public.asignar_rol((select id from public.tenants where slug='cartec'), 'alumno-a', 'docente')$q$, 'NO_AUTORIZADO');

-- 3. Alumno: no gestiona nada --------------------------------------------
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$ begin
  assert (select roles from public.mi_contexto('cartec')) = array['alumno'], 'alumno ve solo su rol';
  assert (select count(*) from public.cursos_que_gestiono((select id from public.tenants where slug='cartec'))) = 0,
         'alumno no gestiona cursos';
end $$;
select pruebas.espera_error($q$select public.crear_modulo((select valor::uuid from pruebas.memo where clave='curso_optica'), 'Intruso')$q$, 'NO_AUTORIZADO');
select pruebas.espera_error($q$select * from public.notas_del_curso((select id from public.cursos where titulo like 'Cinemática%'))$q$, 'NO_AUTORIZADO');

-- 4. Docente de OTRA academia no toca CARTEC ------------------------------
reset role; set request.jwt.claims = '{"sub":"docente-otra"}'; set role authenticated;
select pruebas.espera_error($q$select public.crear_modulo((select valor::uuid from pruebas.memo where clave='curso_optica'), 'Intruso')$q$, 'NO_AUTORIZADO');
do $$ begin
  assert (select count(*) from public.mi_contexto('cartec')) = 1 and (select roles from public.mi_contexto('cartec')) = '{}',
         'en CARTEC no tiene roles';
end $$;

-- 5. Admin: miembros y roles ------------------------------------------------
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$
declare v_t uuid := (select id from public.tenants where slug='cartec');
begin
  assert (select count(*) from public.miembros_institucion(v_t)) >= 3, 'admin ve a los miembros';
  perform public.asignar_rol(v_t, 'alumno-a', 'docente');
  perform public.asignar_rol(v_t, 'alumno-a', 'docente');  -- repetir no falla
  assert (select roles from public.miembros_institucion(v_t) where usuario_id = 'alumno-a') = array['alumno', 'docente'],
         'alumno-a ahora también es docente';
  perform public.quitar_rol(v_t, 'alumno-a', 'docente');
  assert (select roles from public.miembros_institucion(v_t) where usuario_id = 'alumno-a') = array['alumno'],
         'se le quitó el rol docente';
end $$;
select pruebas.espera_error($q$select public.asignar_rol((select id from public.tenants where slug='cartec'), 'docente-otra', 'admin')$q$, 'NO_EXISTE');
select pruebas.espera_error($q$select public.quitar_rol((select id from public.tenants where slug='cartec'), 'admin-cartec', 'admin')$q$, 'ADMIN_PROPIO');  -- quitarse el propio nunca (ver 60_admins.sql)
select pruebas.espera_error($q$select public.asignar_rol((select id from public.tenants where slug='cartec'), 'alumno-a', 'superusuario')$q$, 'membresias_rol_fkey');

reset role;
\echo 'Pruebas de gestión pasaron'
