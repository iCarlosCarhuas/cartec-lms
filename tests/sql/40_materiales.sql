-- =====================================================================
-- Pruebas de materiales (migración 8). Corre después de 10 y 30.
-- =====================================================================
\set ON_ERROR_STOP on

-- 1. Docente registra materiales -----------------------------------------
reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
do $$
declare v_curso uuid := (select id from public.cursos where titulo like 'Cinemática%');
        r record;
begin
  select * into r from public.registrar_material(v_curso, null, 'Guía de ejercicios', 'guia.pdf', 'application/pdf', 1048576);
  assert r.categoria = 'documento', 'un PDF es documento';
  assert r.clave_s3 like 't/%/c/' || v_curso || '/%.pdf', 'la clave la decide la base, con academia y curso';
  insert into pruebas.memo values ('material_pdf', r.material_id::text);
  select * into r from public.registrar_material(v_curso, null, 'Clase grabada', 'clase 1 (final).mp4', 'video/mp4', 734003200);
  insert into pruebas.memo values ('material_video', r.material_id::text);
  assert (select estado from public.materiales where id = r.material_id) = 'pendiente', 'nace pendiente';
end $$;

select pruebas.espera_error($q$select * from public.registrar_material((select id from public.cursos where titulo like 'Cinemática%'), null, 'Programa', 'virus.exe', 'application/x-msdownload', 100)$q$, 'ARCHIVO_NO_PERMITIDO');
select pruebas.espera_error($q$select * from public.registrar_material((select id from public.cursos where titulo like 'Cinemática%'), null, 'Video enorme', 'x.mp4', 'video/mp4', 5368709120)$q$, 'ARCHIVO_DEMASIADO_GRANDE');
select pruebas.espera_error($q$select * from public.registrar_material((select id from public.cursos where titulo like 'Cinemática%'), (select id from public.lecciones where titulo not like '%' || 'zzz' and curso_id <> (select id from public.cursos where titulo like 'Cinemática%') limit 1), 'Otra lección', 'a.pdf', 'application/pdf', 10)$q$, 'NO_EXISTE');
-- Nadie inserta ni actualiza a mano: solo por las funciones
select pruebas.espera_error($q$insert into public.materiales (curso_id, titulo, nombre_archivo, tipo_mime, tamano_bytes, clave_s3) values ((select id from public.cursos limit 1), 'x', 'x', 'application/pdf', 1, 'x')$q$, 'permission denied');
select pruebas.espera_error($q$update public.materiales set estado = 'listo'$q$, 'permission denied');

-- 2. Marcar subido: el tamaño y tipo reales deben coincidir ----------------
do $$ begin
  assert public.marcar_material_subido((select valor::uuid from pruebas.memo where clave='material_pdf'), 1048576, 'application/pdf') = 'listo', 'pdf listo';
  assert public.marcar_material_subido((select valor::uuid from pruebas.memo where clave='material_pdf'), 1, 'application/pdf') = 'listo', 'idempotente';
  assert public.marcar_material_subido((select valor::uuid from pruebas.memo where clave='material_video'), 999, 'video/mp4') = 'error', 'tamaño distinto = error';
end $$;

-- 3. Alumno inscrito ve solo lo listo; otro alumno no ve nada --------------
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$ begin
  assert (select count(*) from public.materiales) = 1, 'alumno inscrito ve solo el material listo';
  assert (select titulo from public.materiales) = 'Guía de ejercicios', 'y es la guía';
end $$;
select pruebas.espera_error($q$select * from public.registrar_material((select id from public.cursos where titulo like 'Cinemática%'), null, 'Intruso', 'a.pdf', 'application/pdf', 10)$q$, 'NO_AUTORIZADO');
select pruebas.espera_error($q$select public.marcar_material_subido((select valor::uuid from pruebas.memo where clave='material_video'), 734003200, 'video/mp4')$q$, 'NO_EXISTE');
delete from public.materiales;  -- la RLS no le deja borrar nada
do $$ begin
  assert (select count(*) from public.materiales) = 1, 'el alumno no pudo borrar';
end $$;

reset role; set request.jwt.claims = '{"sub":"docente-otra"}'; set role authenticated;
do $$ begin
  assert (select count(*) from public.materiales) = 0, 'otra academia no ve materiales de CARTEC';
end $$;

-- 3b. Abrir un material: queda registrado, trae la marca de agua y tiene tope
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$
declare v_marca text;
begin
  select marca into v_marca from public.abrir_material((select valor::uuid from pruebas.memo where clave='material_pdf'));
  assert v_marca like '%alumno-a@prueba.pe%', 'la marca de agua lleva el correo de quien abre: ' || coalesce(v_marca, 'null');
  assert v_marca not like '%(%' and v_marca not like '%,t%' and v_marca not like '%,f%',
    'el correo va solo, sin "(correo,t)": ' || v_marca;
  assert (select count(*) from public.accesos_material) = 0, 'el alumno no lee el registro de accesos';
end $$;
select pruebas.espera_error($q$select * from public.abrir_material((select valor::uuid from pruebas.memo where clave='material_video'))$q$, 'NO_EXISTE');
select pruebas.espera_error($q$insert into public.accesos_material (tenant_id, curso_id, material_id, usuario_id) select tenant_id, curso_id, id, 'alumno-a' from public.materiales$q$, 'permission denied');
reset role; set request.jwt.claims = '{"sub":"docente-otra"}'; set role authenticated;
select pruebas.espera_error($q$select * from public.abrir_material((select valor::uuid from pruebas.memo where clave='material_pdf'))$q$, 'NO_EXISTE');
reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
do $$ begin
  assert (select count(*) from public.accesos_material) = 1, 'el docente ve el registro de su curso';
  assert (select aperturas from public.aperturas_del_curso((select id from public.cursos where titulo like 'Cinemática%'), 7)
           where usuario_id = 'alumno-a') = 1, 'el reporte cuenta las aperturas por alumno';
end $$;
-- Tope: 60 aperturas por hora y persona
reset role;
insert into public.accesos_material (tenant_id, curso_id, material_id, usuario_id)
  select m.tenant_id, m.curso_id, m.id, 'alumno-a' from public.materiales m, generate_series(1, 59)
   where m.id = (select valor::uuid from pruebas.memo where clave='material_pdf');
set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
select pruebas.espera_error($q$select * from public.abrir_material((select valor::uuid from pruebas.memo where clave='material_pdf'))$q$, 'DEMASIADAS_APERTURAS');
reset role;
delete from public.accesos_material;

-- 4. Cuota de la institución ------------------------------------------------
reset role;
update public.tenants set cuota_almacenamiento_bytes = 2000000 where slug = 'cartec';
set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
select pruebas.espera_error($q$select * from public.registrar_material((select id from public.cursos where titulo like 'Cinemática%'), null, 'Otro PDF', 'b.pdf', 'application/pdf', 1500000)$q$, 'CUOTA_EXCEDIDA');
do $$ begin
  assert (select usado_bytes from public.uso_almacenamiento((select id from public.tenants where slug='cartec'))) = 1048576,
         'el uso cuenta lo listo y lo pendiente, no lo que falló';
end $$;
reset role;
update public.tenants set cuota_almacenamiento_bytes = 21474836480 where slug = 'cartec';

-- 5. Borrar el curso borra sus materiales (cascada) y queda en la bitácora -
do $$ begin
  assert (select count(*) from public.bitacora where entidad = 'materiales') >= 3, 'bitácora registra altas y cambios de estado';
end $$;

-- gestiono_curso: el docente sí, el alumno no (así la API decide quién baja el original).
reset role; set request.jwt.claims = '{"sub":"ejemplo-docente-cartec"}'; set role authenticated;
do $$ begin
  assert public.gestiono_curso((select curso_id from public.materiales limit 1)), 'el docente gestiona';
end $$;
reset role; set request.jwt.claims = '{"sub":"alumno-a"}'; set role authenticated;
do $$ begin
  assert not public.gestiono_curso((select curso_id from public.materiales limit 1)), 'el alumno no';
end $$;

reset role;
\echo 'Pruebas de materiales pasaron'
