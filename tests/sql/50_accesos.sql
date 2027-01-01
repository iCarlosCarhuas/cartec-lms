-- =====================================================================
-- Pruebas del acceso por correo autorizado (migración 10).
-- Corre después de 10_rls_y_reglas.sql: reutiliza sus personas y el
-- plan "Mensual de prueba" (30 días, S/ 50).
-- =====================================================================
\set ON_ERROR_STOP on

-- 1. Alguien con cuenta pero SIN autorización no entra a nada -----------
reset role; set request.jwt.claims = '{"sub":"nuevo-c"}'; set role authenticated;
do $$ begin
  assert (select estado from public.activar_acceso('cartec', 'Carla')) = 'no_autorizado', 'no autorizada';
  assert (select count(*) from public.membresias) = 0, 'sin membresía';
  assert (select count(*) from public.contenidos_leccion) = 0, 'no ve contenidos';
  assert (select count(*) from public.planes) = 0, 'no ve los planes';
  assert not public.correo_autorizado('cartec', 'nuevo-c@prueba.pe'), 'su correo no está autorizado';
end $$;
-- No puede autorizarse a sí misma por ningún lado
select pruebas.espera_error($q$select * from public.autorizar_alumno((select id from public.tenants where slug='cartec'),
  'nuevo-c@prueba.pe', 'Carla', (select gen_random_uuid()))$q$, 'NO_AUTORIZADO');
select pruebas.espera_error($q$insert into public.alumnos_autorizados (tenant_id, email, nombre)
  select id, 'nuevo-c@prueba.pe', 'Carla' from public.tenants where slug = 'cartec'$q$, 'permission denied');
select pruebas.espera_error($q$insert into public.membresias (tenant_id, usuario_id, rol)
  select id, 'nuevo-c', 'alumno' from public.tenants where slug = 'cartec'$q$, 'row-level security');
select pruebas.espera_error($q$select public.unirse_a_institucion('cartec')$q$, 'does not exist');

-- 2. El visitante solo sabe si un correo puede crear cuenta -------------
reset role; set request.jwt.claims = '{}'; set role anon;
do $$ begin
  assert public.correo_autorizado('cartec', ' Alumno-A@Prueba.pe '), 'normaliza el correo';
  assert not public.correo_autorizado('cartec', 'x@y.pe'), 'otro correo no';
end $$;
select pruebas.espera_error('select * from public.alumnos_autorizados', 'permission denied');

-- 3. Un docente no administra accesos (solo el admin) -------------------
reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
select pruebas.espera_error($q$select * from public.autorizados_de((select id from public.tenants where slug='cartec'))$q$,
  'NO_AUTORIZADO');
do $$ begin
  assert (select count(*) from public.pagos) = 0, 'el docente no ve pagos';
  assert (select estado from public.activar_acceso('cartec')) = 'activo', 'el docente entra sin suscripción';
end $$;

-- 4. El admin autoriza a Carla con su pago -------------------------------
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$
declare r record;
begin
  select * into r from public.autorizar_alumno((select id from public.tenants where slug='cartec'),
    '  Nuevo-C@Prueba.pe ', 'Carla Nueva', (select id from public.planes where nombre = 'Mensual de prueba'),
    null, null, 'yape', 'op 123');
  assert r.inicio = private.hoy() and r.vence = private.hoy() + 29, '30 días incluyendo hoy';
  insert into pruebas.memo values ('aut_carla', r.autorizado_id::text);
  assert (select email from public.alumnos_autorizados where id = r.autorizado_id) = 'nuevo-c@prueba.pe', 'correo normalizado';
  assert (select monto_centimos from public.pagos_de((select id from public.tenants where slug='cartec'), r.autorizado_id)) = 5000,
         'sin monto, toma el precio del plan';
  assert (select estado from public.autorizados_de((select id from public.tenants where slug='cartec'))
          where id = r.autorizado_id) = 'vigente', 'vigente en el dashboard';
  assert not (select cuenta_creada from public.autorizados_de((select id from public.tenants where slug='cartec'))
              where id = r.autorizado_id), 'todavía no entró';
end $$;
select pruebas.espera_error($q$select * from public.autorizar_alumno((select id from public.tenants where slug='cartec'),
  'no es correo', 'X Y', (select id from public.planes where nombre = 'Mensual de prueba'))$q$, 'CORREO_INVALIDO');
select pruebas.espera_error($q$select * from public.autorizar_alumno((select id from public.tenants where slug='cartec'),
  'z@z.pe', 'Zoe', gen_random_uuid())$q$, 'PLAN_INVALIDO');

-- 5. Carla entra: se enlaza su cuenta y ve el aula ----------------------
reset role; set request.jwt.claims = '{"sub":"nuevo-c"}'; set role authenticated;
do $$ begin
  assert (select estado from public.activar_acceso('cartec')) = 'activo', 'activo';
  assert (select usuario_id from public.alumnos_autorizados) = 'nuevo-c', 'cuenta enlazada';
  assert (select roles from public.mi_contexto('cartec')) = '{alumno}', 'es alumna';
  assert (select acceso_vence from public.mi_contexto('cartec')) = private.hoy() + 29, 'sabe hasta cuándo';
  assert (select count(*) from public.suscripciones) = 1, 've su suscripción';
  assert (select count(*) from public.pagos) = 0, 'los pagos los ve solo el admin';
end $$;

-- 6. Otra cuenta que diga tener el correo de Carla no sirve -----------
-- (el correo sale de Auth, verificado; no de un parámetro)
reset role; set request.jwt.claims = '{"sub":"nuevo-d","email":"nuevo-c@prueba.pe"}'; set role authenticated;
do $$ begin
  assert (select estado from public.activar_acceso('cartec')) = 'no_autorizado', 'su correo real es nuevo-d@prueba.pe';
end $$;
reset role; update auth."user" set "emailVerified" = false where id = 'nuevo-d';
insert into auth."user" (id, email, "emailVerified") values ('sin-verificar', 'sin-verificar@prueba.pe', false);
set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
select * from public.autorizar_alumno((select id from public.tenants where slug='cartec'), 'sin-verificar@prueba.pe',
  'Sin Verificar', (select id from public.planes where nombre = 'Mensual de prueba'));
reset role; set request.jwt.claims = '{"sub":"sin-verificar"}'; set role authenticated;
do $$ begin
  assert (select estado from public.activar_acceso('cartec')) = 'no_autorizado', 'sin verificar el correo no entra';
end $$;

-- 7. Renovar antes de vencer: el periodo nuevo empieza después ----------
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$
declare r record;
begin
  select * into r from public.renovar_acceso((select valor::uuid from pruebas.memo where clave = 'aut_carla'),
    (select id from public.planes where nombre = 'Mensual de prueba'), null, 4500, 'efectivo', null);
  assert r.inicio = private.hoy() + 30 and r.vence = private.hoy() + 59, 'no pierde los días pagados';
  assert (select count(*) from public.pagos_de((select id from public.tenants where slug='cartec'),
          (select valor::uuid from pruebas.memo where clave = 'aut_carla'))) = 2, 'historial con 2 pagos';
end $$;

-- 8. Revocar corta el acceso al instante; restaurar lo devuelve ---------
do $$ begin
  perform public.revocar_acceso((select valor::uuid from pruebas.memo where clave = 'aut_carla'), '  Pidió la baja  ');
  assert (select estado from public.autorizados_de((select id from public.tenants where slug='cartec'))
          where email = 'nuevo-c@prueba.pe') = 'revocado', 'revocado en el dashboard';
end $$;
reset role; set request.jwt.claims = '{"sub":"nuevo-c"}'; set role authenticated;
do $$ begin
  assert (select estado from public.activar_acceso('cartec')) = 'revocado', 'revocado';
  assert (select motivo from public.activar_acceso('cartec')) = 'Pidió la baja', 've el motivo';
  assert (select count(*) from public.cursos where estado = 'borrador') = 0, 'nada extra';
  assert (select roles from public.mi_contexto('cartec')) = '{}', 'sin rol activo';
end $$;
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
select public.restaurar_acceso((select valor::uuid from pruebas.memo where clave = 'aut_carla'));
reset role; set request.jwt.claims = '{"sub":"nuevo-c"}'; set role authenticated;
do $$ begin
  assert (select estado from public.activar_acceso('cartec')) = 'activo', 'restaurado';
end $$;

-- 9. El correo se corrige solo si todavía no creó su cuenta -------------
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
select pruebas.espera_error($q$select public.editar_autorizado((select valor::uuid from pruebas.memo where clave = 'aut_carla'),
  'Carla Nueva', 'otra@prueba.pe')$q$, 'CORREO_ENLAZADO');
select public.editar_autorizado((select valor::uuid from pruebas.memo where clave = 'aut_carla'), 'Carla N. Pérez', 'nuevo-c@prueba.pe');

-- 10. Al vencer, el acceso se corta SOLO (sin ningún proceso) -----------
reset role;
update public.suscripciones s set inicio = private.hoy() - 30, vence = private.hoy() - 1
from public.alumnos_autorizados a where a.id = s.autorizado_id and a.usuario_id = 'alumno-a';
set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$ begin
  assert (select estado from public.activar_acceso('cartec')) = 'vencida', 'vencida';
  assert (select vence from public.activar_acceso('cartec')) = private.hoy() - 1, 'dice cuándo venció';
  assert (select count(*) from public.contenidos_leccion) = 0, 'ya no ve contenidos aunque siga inscrito';
  assert (select count(*) from public.opciones) = 0, 'ni evaluaciones';
  assert (select count(*) from public.certificados) >= 1, 'sus certificados siguen siendo suyos';
end $$;
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$ begin
  assert (select estado from public.autorizados_de((select id from public.tenants where slug = 'cartec'))
          where email = 'alumno-a@prueba.pe') = 'vencido', 'el dashboard lo marca vencido';
  assert (select inicio from public.renovar_acceso((select id from public.alumnos_autorizados where email = 'alumno-a@prueba.pe'),
          (select id from public.planes where nombre = 'Mensual de prueba'), null, null, 'plin', null)) = private.hoy(),
         'renovado después de vencer empieza hoy';
end $$;
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$ begin
  assert (select count(*) from public.contenidos_leccion) > 0, 'renovado, vuelve a ver sus contenidos';
end $$;

-- 11. Equipo: dar rol de docente por correo (solo a quien tiene cuenta) --
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$ begin
  assert public.dar_rol_por_correo((select id from public.tenants where slug='cartec'), 'Profe.Nueva@prueba.pe', 'docente') = 'invitado',
         'sin cuenta todavía: queda invitada';
  assert public.correo_autorizado('cartec', 'profe.nueva@prueba.pe'), 'la invitada puede crear su cuenta';
end $$;
select pruebas.espera_error($q$select public.dar_rol_por_correo((select id from public.tenants where slug='cartec'),
  'nuevo-e@prueba.pe', 'alumno')$q$, 'ROL_INVALIDO');
do $$ begin
  assert public.dar_rol_por_correo((select id from public.tenants where slug='cartec'), 'Nuevo-E@prueba.pe', 'docente') = 'activo',
         'docente nuevo con cuenta: rol inmediato';
end $$;
reset role; set request.jwt.claims = '{"sub":"nuevo-e"}'; set role authenticated;
do $$ begin
  assert (select estado from public.activar_acceso('cartec')) = 'activo', 'un docente no necesita autorización';
  assert (select puede from (select 'docente' = any(roles) puede from public.mi_contexto('cartec')) x), 've su rol';
end $$;
reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
select pruebas.espera_error($q$select public.dar_rol_por_correo((select id from public.tenants where slug='cartec'),
  'nuevo-d@prueba.pe', 'admin')$q$, 'NO_AUTORIZADO');
-- La invitada crea su cuenta, verifica y entra: ya es docente.
reset role; insert into auth."user" (id, email, "emailVerified") values ('profe-nueva', 'profe.nueva@prueba.pe', true);
set request.jwt.claims = '{"sub":"profe-nueva"}'; set role authenticated;
do $$ begin
  assert (select estado from public.activar_acceso('cartec', 'Profe Nueva')) = 'activo', 'la invitación pasa a ser su rol';
  assert (select 'docente' = any(roles) from public.mi_contexto('cartec')), 'es docente';
end $$;
reset role;
do $$ begin
  assert (select count(*) from public.invitaciones_equipo) = 0, 'la invitación se usó';
  assert public.correo_autorizado('cartec', 'nuevo-e@prueba.pe'), 'un docente puede recuperar su contraseña';
end $$;

-- 12. Límite de intentos: ventana por clave ---------------------------
set request.jwt.claims = '{}'; set role anon;
do $$ begin
  assert public.permitir_intento('registro:ip:1.2.3.4', 2, 60), '1.º';
  assert public.permitir_intento('registro:ip:1.2.3.4', 2, 60), '2.º';
  assert not public.permitir_intento('registro:ip:1.2.3.4', 2, 60), '3.º pasa el límite';
  assert public.permitir_intento('registro:ip:5.6.7.8', 2, 60), 'otra IP no se ve afectada';
end $$;
select pruebas.espera_error('select * from private.intentos', 'permission denied');
reset role;
update private.intentos set ventana_inicio = now() - interval '2 minutes';
set role anon;
do $$ begin
  assert public.permitir_intento('registro:ip:1.2.3.4', 2, 60), 'la ventana venció: vuelve a empezar';
end $$;
reset role;
do $$ begin
  assert (select count(*) from private.intentos where clave like '%1.2.3.4%') = 0, 'la clave se guarda como hash';
  assert (select count(*) from public.bitacora where entidad in ('alumnos_autorizados', 'suscripciones', 'pagos')) >= 8,
         'autorizar, renovar, revocar y pagar quedan en la bitácora';
end $$;

-- 13. Código de estudiante y perfil (migración 12) ---------------------
reset role;
do $$
declare v_t uuid := (select id from public.tenants where slug = 'cartec');
begin
  assert (select count(*) from public.alumnos_autorizados where codigo !~ '^CAR-[0-9]{4}-[0-9]{4}$') = 0, 'todos tienen código CAR-AAAA-NNNN';
  assert (select count(distinct codigo) = count(*) from public.alumnos_autorizados where tenant_id = v_t), 'códigos únicos';
end $$;
-- El código no se puede cambiar, ni a mano
update public.alumnos_autorizados set codigo = 'CAR-1999-9999' where email = 'alumno-a@prueba.pe';
do $$ begin
  assert (select codigo from public.alumnos_autorizados where email = 'alumno-a@prueba.pe') <> 'CAR-1999-9999', 'el código no cambia';
end $$;
set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$
declare v_id uuid := (select id from public.autorizados_de((select id from public.tenants where slug='cartec')) where email = 'alumno-a@prueba.pe');
        v jsonb;
begin
  assert (select codigo from public.autorizados_de((select id from public.tenants where slug='cartec')) where id = v_id) like 'CAR-%', 'la lista trae el código';
  insert into pruebas.memo values ('autorizado_a', v_id::text);
  v := public.perfil_alumno(v_id);
  assert v->>'codigo' like 'CAR-%', 'el perfil trae el código';
  assert jsonb_array_length(v->'periodos') >= 1, 'y sus periodos';
  assert jsonb_typeof(v->'cursos') = 'array', 'y sus cursos';
  -- Un alta nueva recibe el siguiente número
  perform public.autorizar_alumno((select id from public.tenants where slug='cartec'), 'Nuevo-Codigo@prueba.pe', 'Nuevo Código',
                                  (select id from public.planes limit 1));
  assert (select codigo from public.alumnos_autorizados where email = 'nuevo-codigo@prueba.pe') ~ '^CAR-[0-9]{4}-[0-9]{4}$', 'alta con código';
end $$;
set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
select pruebas.espera_error($q$select public.perfil_alumno((select valor::uuid from pruebas.memo where clave = 'autorizado_a'))$q$, 'NO_EXISTE');
do $$ begin
  assert public.mi_codigo_estudiante((select id from public.tenants where slug='cartec')) like 'CAR-%', 'el alumno ve su código';
end $$;
reset role; set request.jwt.claims = '{"sub":"docente-otra"}'; set role authenticated;
select pruebas.espera_error($q$select public.perfil_alumno((select valor::uuid from pruebas.memo where clave = 'autorizado_a'))$q$, 'NO_EXISTE');
reset role;
\echo 'Pruebas de código de estudiante pasaron'
