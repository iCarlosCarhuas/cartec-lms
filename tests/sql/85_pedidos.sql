-- Pedidos de ejercicios alternativos (el LMS no llama a ninguna IA).
\set ON_ERROR_STOP 1

reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
do $$
declare v_curso uuid := (select id from public.cursos where titulo like 'Cinemática%');
        v_t uuid := (select tenant_id from public.cursos where titulo like 'Cinemática%');
        r record; v_p uuid;
begin
  select * into r from public.registrar_material_en(v_curso, null, null, 'Práctica 4', 'p4.pdf', 'application/pdf', 10, 'practica');
  insert into pruebas.memo values ('practica_doc', r.material_id);
  v_p := public.crear_pedido_ejercicios(v_curso, r.material_id, null, '5to de secundaria', 12, 40, 40, 20, true, 'documento', 'Cinemática');
  insert into pruebas.memo values ('pedido', v_p);
  assert jsonb_array_length(public.pedidos_ejercicios_del_curso(v_curso)) = 1, 'lo ve en su curso';
  assert (public.pedidos_ejercicios_pendientes(v_t) -> 0 ->> 'material') = 'Práctica 4', 'el conector lo ve con el documento';
  assert (public.pedidos_ejercicios_pendientes(v_t) -> 0 -> 'reparto' ->> 'avanzado')::int = 20, 'con el reparto';
  perform public.tomar_pedido_ejercicios(v_p);
  declare
    v_ops jsonb := '[{"letra":"A","texto":"1"},{"letra":"B","texto":"2"},{"letra":"C","texto":"3"},{"letra":"D","texto":"4"},{"letra":"E","texto":"5"}]';
    v_o uuid; v_v uuid;
  begin
    v_o := public.guardar_ejercicio_de_pedido(v_p, 1, null, 'Original detectado en la práctica', 'intermedio', v_ops, 'C', 'Se resuelve así');
    assert (select x ->> 'estado' from jsonb_array_elements(public.ejercicios_del_curso(v_curso)) x where (x ->> 'id')::uuid = v_o) = 'borrador', 'el original detectado queda en borrador';
    assert (select x ->> 'fuente' from jsonb_array_elements(public.ejercicios_del_curso(v_curso)) x where (x ->> 'id')::uuid = v_o) = 'Práctica 4', 'con la fuente del documento';
    v_v := public.guardar_ejercicio_de_pedido(v_p, 2, v_o, 'Variante del original', 'intermedio', v_ops, 'B', 'Así');
    assert public.guardar_ejercicio_de_pedido(v_p, 2, v_o, 'Repetida por reintento', 'intermedio', v_ops, 'B', 'Así') = v_v, 'un reintento no duplica';
    perform public.fallar_pedido_ejercicios(v_p, 'Límite de uso del plan; retomar luego.');
    assert (public.pedidos_ejercicios_pendientes(v_t) -> 0 ->> 'estado') = 'fallido', 'fallido sigue en la cola';
    assert (public.pedidos_ejercicios_pendientes(v_t) -> 0 ->> 'ejercicios_hechos')::int = 2, 'con lo hecho';
    perform public.tomar_pedido_ejercicios(v_p);   -- se retoma
  end;
  perform public.terminar_pedido_ejercicios(v_p, 'Detecté 6 ejercicios y creé 12 variantes en borrador.');
  assert (public.pedidos_ejercicios_del_curso(v_curso) -> 0 ->> 'estado') = 'listo', 'listo';
  assert jsonb_array_length(public.pedidos_ejercicios_pendientes(v_t)) = 0, 'ya no está pendiente';
end $$;
select pruebas.espera_error($q$select public.cancelar_pedido_ejercicios((select valor::uuid from pruebas.memo where clave='pedido'))$q$, 'PEDIDO_CERRADO');
select pruebas.espera_error($q$select public.crear_pedido_ejercicios((select id from public.cursos where titulo like 'Cinemática%'), (select valor::uuid from pruebas.memo where clave='practica_doc'), null, '5to', 5, 50, 30, 30)$q$, 'check');
do $$ declare v uuid;
begin
  v := public.crear_pedido_ejercicios((select id from public.cursos where titulo like 'Cinemática%'), (select valor::uuid from pruebas.memo where clave='practica_doc'), null, '5to', 5, 100, 0, 0);
  insert into pruebas.memo values ('pedido2', v);
end $$;
select pruebas.espera_error($q$select public.crear_pedido_ejercicios((select id from public.cursos where titulo like 'Cinemática%'), (select valor::uuid from pruebas.memo where clave='practica_doc'), null, '5to', 5, 100, 0, 0)$q$, 'PEDIDO_ABIERTO');

-- Otro docente de otra academia no lo ve ni lo toma; el alumno tampoco.
reset role; set request.jwt.claims = '{"sub":"docente-otra"}'; set role authenticated;
select pruebas.espera_error($q$select public.tomar_pedido_ejercicios((select valor::uuid from pruebas.memo where clave='pedido2'))$q$, 'NO_AUTORIZADO');
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
select pruebas.espera_error($q$select public.pedidos_ejercicios_del_curso((select id from public.cursos where titulo like 'Cinemática%'))$q$, 'NO_AUTORIZADO');
select pruebas.espera_error($q$select * from public.pedidos_ejercicios$q$, 'permission denied');
reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
do $$ begin perform public.cancelar_pedido_ejercicios((select valor::uuid from pruebas.memo where clave='pedido2')); end $$;
reset role;
delete from public.materiales where id = (select valor::uuid from pruebas.memo where clave='practica_doc');
\echo 'OK: pedidos de ejercicios'
