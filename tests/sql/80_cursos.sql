-- Cursos: editar, estado, papelera, deshacer y borrar para siempre.
\set ON_ERROR_STOP 1

reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
do $$
declare
  v_t uuid := (select tenant_id from public.cursos where titulo like 'Cinemática%');
  v_c uuid;
begin
  insert into public.cursos (tenant_id, titulo, descripcion) values (v_t, 'Óptica de prueba', 'Lentes') returning id into v_c;
  insert into pruebas.memo values ('curso_nuevo', v_c);

  perform public.editar_curso(v_c, 'Óptica geométrica', 'Lentes y espejos');
  assert (select titulo from public.cursos where id = v_c) = 'Óptica geométrica', 'editado';
  assert public.deshacer_cambio_curso(v_c) = 'editar', 'deshace la edición';
  assert (select titulo || '|' || descripcion from public.cursos where id = v_c) = 'Óptica de prueba|Lentes', 'vuelve a lo de antes';

  perform public.cambiar_estado_curso(v_c, 'archivado');
  assert public.deshacer_cambio_curso(v_c) = 'estado', 'deshace el archivado';
  assert (select estado from public.cursos where id = v_c) = 'borrador', 'vuelve a borrador';

  perform public.eliminar_curso(v_c);
  assert not exists (select 1 from public.cursos_que_gestiono(v_t) where curso_id = v_c), 'fuera de Mis cursos';
  assert exists (select 1 from public.cursos_en_papelera(v_t) where curso_id = v_c), 'en la papelera';
  assert public.deshacer_cambio_curso(v_c) = 'eliminar', 'deshace el borrado';
  assert exists (select 1 from public.cursos_que_gestiono(v_t) where curso_id = v_c), 'de vuelta en Mis cursos';

  perform public.eliminar_curso(v_c);
  perform public.restaurar_curso(v_c);
  assert exists (select 1 from public.cursos_que_gestiono(v_t) where curso_id = v_c), 'restaurado desde la papelera';
  perform public.eliminar_curso(v_c);
end $$;
select pruebas.espera_error($q$select public.editar_curso((select valor::uuid from pruebas.memo where clave='curso_nuevo'), 'Otro título', '')$q$, 'CURSO_EN_PAPELERA');
select pruebas.espera_error($q$select public.cambiar_estado_curso((select id from public.cursos where titulo like 'Cinemática%'), 'publicado')$q$, 'RESPUESTA_INVALIDA');
select pruebas.espera_error($q$select public.eliminar_curso_definitivo((select valor::uuid from pruebas.memo where clave='curso_nuevo'))$q$, 'NO_AUTORIZADO');

-- Un curso publicado con alumnos en la papelera: el alumno deja de verlo.
do $$ begin perform public.eliminar_curso((select id from public.cursos where titulo like 'Cinemática%')); end $$;
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$ begin
  assert not exists (select 1 from public.cursos where titulo like 'Cinemática%'), 'el alumno no ve un curso en la papelera';
  assert not exists (select 1 from public.v_mi_avance where curso_titulo like 'Cinemática%'), 'ni en Mi aprendizaje';
end $$;
reset role; set request.jwt.claims = '{}'; set role anon;
do $$ begin assert not exists (select 1 from public.cursos where titulo like 'Cinemática%'), 'ni en el catálogo'; end $$;

-- Admin: borrar para siempre solo desde la papelera y sin alumnos.
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
select pruebas.espera_error($q$select public.eliminar_curso_definitivo((select id from public.cursos where titulo like 'Cinemática%'))$q$, 'CURSO_CON_ALUMNOS');
do $$ begin
  perform public.restaurar_curso((select id from public.cursos where titulo like 'Cinemática%'));
end $$;
select pruebas.espera_error($q$select public.eliminar_curso_definitivo((select id from public.cursos where titulo like 'Cinemática%'))$q$, 'CURSO_FUERA_DE_PAPELERA');
do $$ begin
  perform public.eliminar_curso_definitivo((select valor::uuid from pruebas.memo where clave='curso_nuevo'));
  assert not exists (select 1 from public.cursos where id = (select valor::uuid from pruebas.memo where clave='curso_nuevo')), 'borrado';
end $$;
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$ begin assert exists (select 1 from public.v_mi_avance where curso_titulo like 'Cinemática%'), 'restaurado: el alumno lo ve otra vez'; end $$;

-- Otra academia no toca nada.
reset role; set request.jwt.claims = '{"sub":"docente-otra"}'; set role authenticated;
select pruebas.espera_error($q$select public.editar_curso((select id from public.cursos where titulo like 'Cinemática%'), 'Mío', '')$q$, 'NO_AUTORIZADO');
select pruebas.espera_error($q$select * from public.cursos_historial$q$, 'permission denied');
-- Material en un módulo: si se borra el módulo, pasa a "todo el curso".
reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
do $$
declare v_curso uuid := (select id from public.cursos where titulo like 'Cinemática%');
        v_mod uuid; r record;
begin
  v_mod := public.crear_modulo(v_curso, 'Módulo para materiales');
  select * into r from public.registrar_material_en(v_curso, v_mod, null, 'Separata del módulo', 's.pdf', 'application/pdf', 10);
  assert (select modulo_id from public.materiales where id = r.material_id) = v_mod, 'queda en el módulo';
  delete from public.modulos where id = v_mod;
  assert (select modulo_id from public.materiales where id = r.material_id) is null, 'pasa a todo el curso';
  delete from public.materiales where id = r.material_id;
  select * into r from public.registrar_material_en(v_curso, null, null, 'Práctica 3', 'p3.pdf', 'application/pdf', 10, 'practica');
  assert (select seccion from public.materiales where id = r.material_id) = 'practica', 'queda en Práctica';
  -- La lección es la clase: se mueve el archivo a una lección sin texto y
  -- se le cambia la categoría.
  v_mod := public.crear_modulo(v_curso, 'Sesión 01');
  declare v_lec uuid := public.crear_leccion(v_mod, 'Clase 1: caída libre', 'archivo', null, '', null, null);
  begin
    perform public.reubicar_material(r.material_id, null, v_lec, 'fuentes');
    assert (select leccion_id from public.materiales where id = r.material_id) = v_lec, 'movido a la lección';
    assert (select seccion from public.materiales where id = r.material_id) = 'fuentes', 'ahora en Fuentes';
    perform pruebas.espera_error(format($q$select public.reubicar_material(%L, null, null, 'otra')$q$, r.material_id), 'RESPUESTA_INVALIDA');
  end;
  delete from public.materiales where id = r.material_id;
  delete from public.modulos where id = v_mod;
end $$;
select pruebas.espera_error($q$select * from public.registrar_material_en((select id from public.cursos where titulo like 'Cinemática%'), (select id from public.modulos limit 1), (select id from public.lecciones limit 1), 'X', 'x.pdf', 'application/pdf', 10)$q$, 'RESPUESTA_INVALIDA');
reset role;
\echo 'OK: cursos (editar, papelera, deshacer)'
