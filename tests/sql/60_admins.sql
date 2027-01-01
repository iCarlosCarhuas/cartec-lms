-- Nadie se quita su propio admin; la academia nunca queda sin admin.
\set ON_ERROR_STOP 1

-- Un segundo admin para probar (alumno-a ya es miembro).
reset role; set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
select public.asignar_rol((select id from public.tenants where slug='cartec'), 'alumno-a', 'admin');
do $$
declare v_t uuid := (select id from public.tenants where slug='cartec');
begin
  assert (select es_yo from public.miembros_institucion(v_t) where usuario_id = 'admin-cartec'), 'marca mi fila';
  assert not (select es_yo from public.miembros_institucion(v_t) where usuario_id = 'alumno-a'), 'la de otro no';
end $$;

-- Aunque haya otro admin, quitarse el propio está prohibido por todos los caminos.
select pruebas.espera_error($q$select public.quitar_rol((select id from public.tenants where slug='cartec'), 'admin-cartec', 'admin')$q$, 'ADMIN_PROPIO');
select pruebas.espera_error($q$delete from public.membresias where usuario_id = 'admin-cartec' and rol = 'admin'$q$, 'ADMIN_PROPIO');
select pruebas.espera_error($q$update public.membresias set rol = 'alumno' where usuario_id = 'admin-cartec' and rol = 'admin'$q$, 'ADMIN_PROPIO');

-- A otro sí se le puede quitar (queda admin-cartec).
select public.quitar_rol((select id from public.tenants where slug='cartec'), 'alumno-a', 'admin');
do $$ begin
  assert not exists (select 1 from public.membresias where usuario_id = 'alumno-a' and rol = 'admin'), 'se quitó a otro';
  assert exists (select 1 from public.membresias where usuario_id = 'admin-cartec' and rol = 'admin'), 'el propio sigue';
end $$;

-- El dueño de la base (sin sesión) sí puede, para reparar a mano.
reset role; reset request.jwt.claims;
delete from public.membresias where usuario_id = 'admin-cartec' and rol = 'admin';
insert into public.membresias (tenant_id, usuario_id, rol)
  select id, 'admin-cartec', 'admin' from public.tenants where slug = 'cartec';

-- Reparación: una bitácora de "se quitó su propio admin" (como pasó antes
-- de esta regla) devuelve el rol.
delete from public.membresias where usuario_id = 'admin-cartec' and rol = 'admin';
insert into public.bitacora (tenant_id, actor_id, accion, entidad, entidad_id, detalle)
  select id, 'admin-cartec', 'membresias.delete', 'membresias', gen_random_uuid()::text,
         jsonb_build_object('usuario_id', 'admin-cartec', 'rol', 'admin')
  from public.tenants where slug = 'cartec';
do $$ begin
  assert private.reparar_admins_propios() = 1, 'devolvió un rol';
  assert exists (select 1 from public.membresias where usuario_id = 'admin-cartec' and rol = 'admin'), 'admin devuelto';
  assert private.reparar_admins_propios() = 0, 'repetir no duplica';
end $$;

\echo 'Pruebas de admins protegidos pasaron'

-- Doble factor: sin él, el rol admin no cuenta en la base.
reset role; update auth."user" set "twoFactorEnabled" = false where id = 'admin-cartec';
set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
select pruebas.espera_error($q$select * from public.miembros_institucion((select id from public.tenants where slug='cartec'))$q$, 'NO_AUTORIZADO');
do $$ begin
  assert (select doble_factor from public.mi_contexto('cartec')) = false, 'la app sabe que falta';
  assert (select 'admin' = any (roles) from public.mi_contexto('cartec')), 'sigue figurando como admin';
end $$;
select pruebas.espera_error($q$select public.quitar_rol((select id from public.tenants where slug='cartec'), 'alumno-a', 'alumno')$q$, 'NO_AUTORIZADO');
-- El rol docente sí sigue valiendo.
do $$ begin
  assert private.tengo_rol((select id from public.tenants where slug='cartec'), array['admin', 'docente'])
         = exists (select 1 from public.membresias where usuario_id = 'admin-cartec' and rol = 'docente'),
         'docente no depende del doble factor';
end $$;

-- El interruptor de emergencia del dueño de la base lo suelta.
reset role; insert into private.seguridad_academia (tenant_id, exige_doble_factor_admin)
  select id, false from public.tenants where slug = 'cartec';
set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$ begin
  assert (select count(*) from public.miembros_institucion((select id from public.tenants where slug='cartec'))) >= 1, 'interruptor';
end $$;
reset role; delete from private.seguridad_academia;
reset role; update auth."user" set "twoFactorEnabled" = true where id = 'admin-cartec';
set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$ begin
  assert (select doble_factor from public.mi_contexto('cartec')), 'con doble factor';
  assert (select count(*) from public.miembros_institucion((select id from public.tenants where slug='cartec'))) >= 1, 'vuelve a ver miembros';
end $$;

-- Si Auth no expone la marca, no se bloquea a nadie (NULL).
reset role; alter table auth."user" rename column "twoFactorEnabled" to tfa_oculta;
set request.jwt.claims = '{"sub":"admin-cartec"}'; set role authenticated;
do $$ begin
  assert (select doble_factor from public.mi_contexto('cartec')) is null, 'no se sabe';
  assert (select count(*) from public.miembros_institucion((select id from public.tenants where slug='cartec'))) >= 1, 'sin marca no bloquea';
end $$;
reset role; alter table auth."user" rename column tfa_oculta to "twoFactorEnabled";

\echo 'Pruebas de doble factor pasaron'
