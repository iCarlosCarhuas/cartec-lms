-- Mi perfil y Ajustes: cada quien lee y cambia solo lo suyo.
\set ON_ERROR_STOP 1

reset role; set request.jwt.claims = '{"sub":"alumno-a","email":"alumno-a@correo.pe"}'; set role authenticated;
do $$
declare v_t uuid := (select id from public.tenants where slug = 'cartec');
        v jsonb;
begin
  v := public.mi_perfil(v_t);
  assert v ->> 'nombre' is not null, 'trae su nombre';
  assert v -> 'preferencias' ->> 'tema' = 'sistema', 'tema por defecto';
  assert (v ->> 'codigo') like 'CAR-%', 'el alumno ve su código';

  perform public.guardar_mi_perfil('  Ana   Alumna ', '+51 987 654 321');
  v := public.mi_perfil(v_t);
  assert v ->> 'nombre' = 'Ana   Alumna' and v ->> 'telefono' = '+51 987 654 321', 'guarda nombre y teléfono';
  perform pruebas.espera_error($q$select public.guardar_mi_perfil('A', null)$q$, 'NOMBRE_INVALIDO');
  perform pruebas.espera_error($q$select public.guardar_mi_perfil('Ana Alumna', 'llámame')$q$, 'TELEFONO_INVALIDO');

  perform public.guardar_mi_foto('data:image/png;base64,iVBORw0KGgo=');
  assert public.mi_perfil(v_t) ->> 'foto' like 'data:image/png;base64,%', 'guarda la foto';
  perform pruebas.espera_error($q$select public.guardar_mi_foto('https://malo.example/x.png')$q$, 'FOTO_INVALIDA');
  perform pruebas.espera_error($q$select public.guardar_mi_foto('data:image/svg+xml;base64,PHN2Zz4=')$q$, 'FOTO_INVALIDA');
  perform public.guardar_mi_foto(null);

  v := public.guardar_preferencias('{"tema":"oscuro","avisos_clases":false}');
  assert v ->> 'tema' = 'oscuro' and v ->> 'avisos_clases' = 'false', 'guarda preferencias';
  perform pruebas.espera_error($q$select public.guardar_preferencias('{"tema":"rosa"}')$q$, 'PREFERENCIA_INVALIDA');
  perform pruebas.espera_error($q$select public.guardar_preferencias('{"es_admin":true}')$q$, 'PREFERENCIA_INVALIDA');
  perform public.guardar_preferencias('{"tema":"sistema","avisos_clases":true}');
end $$;

-- El teléfono y la foto no se leen de la tabla, ni siquiera el propio.
select pruebas.espera_error($q$select telefono from public.perfiles limit 1$q$, 'permission denied');
select pruebas.espera_error($q$select foto from public.perfiles limit 1$q$, 'permission denied');
select count(*) >= 1 as ve_nombres from public.perfiles;
reset role;
\echo 'OK: mi perfil y ajustes'
