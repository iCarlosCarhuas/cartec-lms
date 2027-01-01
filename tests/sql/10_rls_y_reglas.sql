-- =====================================================================
-- Pruebas de seguridad por fila (RLS) y reglas de negocio en la base.
-- Cada bloque cambia de "persona" con:
--   set request.jwt.claims = '{"sub":"<id>"}'; set role authenticated;
-- tal como hace el Data API con el token del usuario.
-- =====================================================================
\set ON_ERROR_STOP on

-- Utilidades de prueba (schema aparte, invoker: corren con el rol actual)
create schema pruebas;
grant usage on schema pruebas to anon, authenticated;
create function pruebas.espera_error(p_sql text, p_esperado text) returns void
  language plpgsql as $$
begin
  execute p_sql;
  raise exception 'Se esperaba el error % y no hubo error: %', p_esperado, p_sql;
exception when others then
  if sqlerrm not like '%' || p_esperado || '%' then
    raise exception 'Se esperaba % pero llegó: % (%)', p_esperado, sqlerrm, p_sql;
  end if;
end $$;
grant execute on function pruebas.espera_error(text, text) to anon, authenticated;
create table pruebas.memo (clave text primary key, valor text);
grant select, insert, update on pruebas.memo to anon, authenticated;

-- Atajo de las pruebas: la persona pide acceso y el admin la acepta
-- (flujo de la migración 10). Corre como dueño y cambia de rol adentro.
create function pruebas.entrar_aceptado(p_sub text, p_nombre text) returns void
  language plpgsql as $f$
declare v_plan uuid;
begin
  perform set_config('role', 'authenticated', true);
  -- El admin autoriza su correo con un plan...
  perform set_config('request.jwt.claims', '{"sub":"admin-cartec"}', true);
  select id into v_plan from public.planes where nombre = 'Mensual de prueba';
  if v_plan is null then
    insert into public.planes (tenant_id, nombre, duracion_dias, precio_centimos)
    select id, 'Mensual de prueba', 30, 5000 from public.tenants where slug = 'cartec'
    returning id into v_plan;
  end if;
  if not exists (select 1 from public.alumnos_autorizados where email = p_sub || '@prueba.pe') then
    perform public.autorizar_alumno((select id from public.tenants where slug = 'cartec'), p_sub || '@prueba.pe',
                                    p_nombre, v_plan, null, null, 'efectivo', 'prueba');
  end if;
  -- ...y la persona entra con ese correo.
  perform set_config('request.jwt.claims', json_build_object('sub', p_sub)::text, true);
  perform public.activar_acceso('cartec', p_nombre);
end $f$;
grant execute on function pruebas.entrar_aceptado(text, text) to authenticated;

-- Datos de la prueba (como dueño, sin RLS) -----------------------------
insert into public.tenants (id, slug, nombre, registro_abierto)
values ('00000000-0000-0000-0000-0000000000b2', 'otra-academia', 'Otra Academia', false);
insert into public.perfiles values ('admin-cartec', 'Admin CARTEC'), ('docente-otra', 'Docente Otra');
-- Cuentas de Auth (correo verificado) de las personas de las pruebas.
insert into auth."user" (id, name, email, "emailVerified")
select sub, sub, sub || '@prueba.pe', true
from unnest(array['admin-cartec', 'docente-otra', 'alumno-a', 'alumno-b', 'nuevo-c', 'nuevo-d', 'nuevo-e']) sub
on conflict do nothing;
-- El admin de las pruebas ya activó su doble factor (ver 60_admins.sql).
update auth."user" set "twoFactorEnabled" = true where id = 'admin-cartec';
insert into public.membresias (tenant_id, usuario_id, rol)
select id, 'admin-cartec', 'admin' from public.tenants where slug = 'cartec';
insert into public.membresias values ('00000000-0000-0000-0000-0000000000b2', 'docente-otra', 'docente');
insert into public.cursos (tenant_id, docente_id, titulo, estado)
values ('00000000-0000-0000-0000-0000000000b2', 'docente-otra', 'Curso secreto de otra academia', 'borrador');

-- 1. Visitante (anon) ---------------------------------------------------
reset role; set request.jwt.claims = '{}'; set role anon;
do $$ begin
  assert (select count(*) from public.cursos) = 3, 'anon debe ver solo los 3 cursos publicados';
  assert (select count(*) from public.lecciones) = 12, 'anon ve el temario (títulos) de cursos publicados';
  assert (select count(*) from public.tenants) = 2, 'las instituciones son públicas';
end $$;
select pruebas.espera_error('select * from public.contenidos_leccion', 'permission denied');
select pruebas.espera_error('select * from public.inscripciones', 'permission denied');
select pruebas.espera_error('select * from public.respuestas_correctas', 'permission denied');
select pruebas.espera_error('select * from public.activar_acceso(''cartec'')', 'permission denied');
do $$ begin
  assert (select cursos_activos from public.estadisticas_publicas('cartec')) = 3, 'estadísticas públicas';
end $$;

-- 2. Alumno A se une, se inscribe y avanza -----------------------------
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
select pruebas.entrar_aceptado('alumno-a', 'Ana Alumna');
select pruebas.entrar_aceptado('alumno-a', 'Ana Alumna');   -- idempotente
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$ begin
  assert (select count(*) from public.membresias) = 1, 'A ve solo su membresía';
  assert (select count(*) from public.contenidos_leccion) = 0, 'sin inscripción no ve contenidos';
  assert (select count(*) from public.evaluaciones) = 0, 'sin inscripción no ve evaluaciones';
end $$;
do $$ begin assert (select estado from public.activar_acceso('otra-academia')) = 'no_autorizado', 'sin autorización en otra academia'; end $$;

-- Curso de física (publicado)
insert into pruebas.memo
select 'curso_fisica', id::text from public.cursos where titulo like 'Cinemática%';
select public.inscribirme((select valor::uuid from pruebas.memo where clave = 'curso_fisica'));
select public.inscribirme((select valor::uuid from pruebas.memo where clave = 'curso_fisica')); -- idempotente
do $$ begin
  assert (select count(*) from public.inscripciones) = 1, 'una sola inscripción';
  assert (select count(*) from public.contenidos_leccion) = 4, 'inscrito ve los 4 contenidos de física';
  assert (select count(*) from public.opciones) = 12, 've las opciones de su evaluación';
  assert (select count(*) from public.respuestas_correctas) = 0, 'NUNCA ve las claves';
  assert (select porcentaje from public.v_mi_avance) = 0, 'avance inicial 0%';
  assert (select siguiente_leccion_titulo from public.v_mi_avance) = '¿Qué es la velocidad?', 'siguiente = la primera';
end $$;

-- Completa la primera lección
select public.completar_leccion((select siguiente_leccion_id from public.v_mi_avance));
select public.completar_leccion((select id from public.lecciones where titulo = '¿Qué es la velocidad?')); -- repetida
do $$ begin
  assert (select lecciones_completadas from public.v_mi_avance) = 1, 'una completada';
  assert (select porcentaje from public.v_mi_avance) = 25.0, '1 de 4 = 25%';
  assert (select siguiente_leccion_titulo from public.v_mi_avance) = 'MRU y MRUV con ejemplos', 'avanza en orden';
  assert (select cardinality(lecciones_completadas) from public.mi_estado_en_curso(
            (select valor::uuid from pruebas.memo where clave = 'curso_fisica'))) = 1, 'mi estado en el curso';
end $$;

-- No puede marcar lecciones de un curso donde no está inscrito
select pruebas.espera_error(
  $q$select public.completar_leccion((select id from public.lecciones where titulo = 'MCD y MCM en problemas'))$q$,
  'NO_INSCRITO');
-- Ni inscribir a otra persona
select pruebas.espera_error(
  $q$insert into public.inscripciones (curso_id, alumno_id) values ((select valor::uuid from pruebas.memo where clave='curso_fisica'), 'alumno-b')$q$,
  'permission denied');
-- Ni insertar intentos o certificados a mano
select pruebas.espera_error(
  $q$insert into public.certificados (tenant_id, inscripcion_id, intento_id, codigo) values (gen_random_uuid(), gen_random_uuid(), gen_random_uuid(), 'AAAA-AAAA-AAAA-AAAA')$q$,
  'permission denied');
-- Ni inscribirse en un borrador
select pruebas.espera_error(
  $q$select public.inscribirme((select id from public.cursos where estado='borrador' limit 1))$q$,
  'row-level security');

-- 3. Rinde la evaluación final --------------------------------------------
-- Intento 1: todo mal (marca siempre la primera opción, que es incorrecta)
do $$
declare r record; v jsonb;
begin
  select jsonb_agg(jsonb_build_object('pregunta_id', p.id,
           'opciones', jsonb_build_array((select o.id from public.opciones o where o.pregunta_id = p.id and o.orden = 1))))
    into v
  from public.preguntas p;
  select * into r from public.enviar_intento((select id from public.evaluaciones), v);
  assert r.numero = 1 and r.nota = 0 and not r.aprobado and r.certificado_codigo is null, 'intento 1 desaprobado';
  assert r.intentos_restantes = 2, 'quedan 2 intentos';
end $$;

-- Respuesta con una opción de OTRA evaluación: rechazada
select pruebas.espera_error(
  $q$select * from public.enviar_intento((select id from public.evaluaciones),
     jsonb_build_array(jsonb_build_object('pregunta_id', (select id from public.preguntas order by orden limit 1),
                                          'opciones', jsonb_build_array(gen_random_uuid()))))$q$,
  'RESPUESTA_INVALIDA');

-- Intento 2: todo bien (orden 2 es la correcta en las 3 preguntas de física)
do $$
declare r record; v jsonb;
begin
  select jsonb_agg(jsonb_build_object('pregunta_id', p.id,
           'opciones', jsonb_build_array((select o.id from public.opciones o where o.pregunta_id = p.id and o.orden = 2))))
    into v
  from public.preguntas p;
  select * into r from public.enviar_intento((select id from public.evaluaciones), v);
  assert r.numero = 2 and r.nota = 100 and r.aprobado, 'intento 2 aprobado con 100';
  assert r.certificado_codigo ~ '^[A-F0-9]{4}(-[A-F0-9]{4}){3}$', 'certificado emitido con código válido';
  insert into pruebas.memo values ('codigo', r.certificado_codigo);
end $$;
select pruebas.espera_error(
  $q$select * from public.enviar_intento((select id from public.evaluaciones), '[{"pregunta_id":"00000000-0000-0000-0000-000000000000","opciones":[]}]')$q$,
  'YA_APROBADA');
do $$ begin
  assert (select count(*) from public.intentos) = 2, 'A ve sus 2 intentos';
  assert (select count(*) from public.certificados) = 1, 'A ve su certificado';
  assert (select count(*) from public.bitacora) = 0, 'el alumno no ve la bitácora';
end $$;

-- 4. Alumno B no ve nada de A -------------------------------------------
reset role; set request.jwt.claims = '{"sub":"alumno-b"}'; set role authenticated;
select pruebas.entrar_aceptado('alumno-b', 'Beto Alumno');
reset role; set request.jwt.claims = '{"sub":"alumno-b"}'; set role authenticated;
do $$ begin
  assert (select count(*) from public.inscripciones) = 0, 'B no ve inscripciones de A';
  assert (select count(*) from public.progreso_lecciones) = 0, 'B no ve progreso de A';
  assert (select count(*) from public.intentos) = 0, 'B no ve intentos de A';
  assert (select count(*) from public.certificados) = 0, 'B no ve certificados de A';
  assert (select count(*) from public.perfiles) = 1, 'B solo ve su propio perfil';
end $$;
select pruebas.espera_error(
  $q$select public.resumen_institucion((select id from public.tenants where slug='cartec'))$q$,
  'NO_AUTORIZADO');

-- 5. Verificación pública del certificado -------------------------------
reset role; set request.jwt.claims = '{}'; set role anon;
do $$ begin
  assert (select alumno from public.verificar_certificado((select valor from pruebas.memo where clave='codigo'))) = 'Ana Alumna',
    'el certificado se verifica con su código';
  assert (select count(*) from public.verificar_certificado('AAAA-BBBB-CCCC-DDDD')) = 0, 'código falso: nada';
  assert (select count(*) from public.verificar_certificado('''; drop table x; --')) = 0, 'basura: nada';
end $$;

-- 6. Docente del curso ve el avance de sus alumnos ----------------------
reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
do $$ begin
  assert (select count(*) from public.inscripciones) = 1, 'docente ve la inscripción de A';
  assert (select count(*) from public.v_mi_avance) = 0, 'v_mi_avance muestra solo lo propio, no lo de sus alumnos';
  assert (select count(*) from public.intentos) = 2, 'docente ve los intentos de A';
  assert (select count(*) from public.respuestas_correctas) > 0, 'docente ve las claves de sus cursos';
  assert (select count(*) from public.cursos where estado = 'borrador') = 1, 've su borrador';
  assert (select count(*) from public.cursos where titulo like 'Curso secreto%') = 0, 'no ve borradores de otra institución';
end $$;
-- Crea un curso, un módulo y una lección: tenant_id lo pone la base
insert into public.cursos (tenant_id, titulo, descripcion)
select id, 'Óptica básica', 'Prueba' from public.tenants where slug = 'cartec';
insert into public.modulos (curso_id, titulo, orden)
select id, 'Luz', 1 from public.cursos where titulo = 'Óptica básica';
insert into public.lecciones (modulo_id, titulo, tipo, orden)
select m.id, 'Reflexión', 'texto', 1 from public.modulos m join public.cursos c on c.id = m.curso_id where c.titulo = 'Óptica básica';
do $$ begin
  assert (select l.tenant_id = c.tenant_id and l.curso_id = c.id
          from public.lecciones l join public.cursos c on c.titulo = 'Óptica básica' where l.titulo = 'Reflexión'),
    'la lección heredó tenant_id y curso_id del módulo';
end $$;
-- Intentar crear un curso en OTRA institución: rechazado
select pruebas.espera_error(
  $q$insert into public.cursos (tenant_id, titulo) values ('00000000-0000-0000-0000-0000000000b2', 'Intruso')$q$,
  'row-level security');
-- Publicar fija la fecha (trigger) y queda en la bitácora
update public.cursos set estado = 'publicado' where titulo = 'Óptica básica';
do $$ begin
  assert (select publicado_en is not null from public.cursos where titulo = 'Óptica básica'), 'publicado_en automático';
end $$;

-- 7. Docente de OTRA institución no ve nada de CARTEC ------------------
reset role; set request.jwt.claims = '{"sub":"docente-otra"}'; set role authenticated;
do $$ begin
  assert (select count(*) from public.inscripciones) = 0, 'aislamiento entre instituciones (inscripciones)';
  assert (select count(*) from public.intentos) = 0, 'aislamiento entre instituciones (intentos)';
  assert (select count(*) from public.respuestas_correctas) = 0, 'aislamiento entre instituciones (claves)';
  assert (select count(*) from public.contenidos_leccion) = 0, 'aislamiento entre instituciones (contenidos)';
end $$;

-- 8. Admin de CARTEC: bitácora y reporte --------------------------------
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$ begin
  assert (select count(*) from public.bitacora where accion = 'intentos.insert') = 2, 'bitácora registra los 2 intentos';
  assert (select count(*) from public.bitacora where accion = 'certificados.insert') = 1, 'bitácora registra el certificado';
  assert (select count(*) from public.bitacora where accion = 'cursos.update') = 1, 'bitácora registra la publicación';
  assert (select count(*) from public.membresias) >= 3, 'admin ve las membresías de su institución';
end $$;
select pruebas.espera_error('select * from private.bitacora_2026', 'permission denied');
select pruebas.espera_error('select * from private.mv_resumen_curso', 'permission denied');

-- Reporte (forzamos refresco para ver los datos recién creados)
reset role;
update private.refrescos set refrescado_en = now() - interval '1 hour';
set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$ begin
  assert (select inscritos from public.resumen_institucion((select id from public.tenants where slug='cartec'))
          where titulo like 'Cinemática%') = 1, 'reporte: 1 inscrito en física';
  assert (select certificados from public.resumen_institucion((select id from public.tenants where slug='cartec'))
          where titulo like 'Cinemática%') = 1, 'reporte: 1 certificado';
end $$;

reset role;
\echo 'Todas las pruebas de RLS y reglas pasaron'
