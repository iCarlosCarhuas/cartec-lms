-- =====================================================================
-- 8. Materiales del curso: documentos, imágenes y videos.
--
-- Regla de oro: los ARCHIVOS viven en S3 y aquí solo sus METADATOS.
-- Una base de datos no es un buen lugar para gigas de video: crece,
-- se vuelve lenta de respaldar y cara. La tabla guarda qué es, de
-- quién es, cuánto pesa, en qué estado está y su CLAVE en S3.
--
-- Flujo:
--   1. registrar_material()  → fila 'pendiente' + clave decidida AQUÍ
--      (el navegador nunca elige la ruta: no puede escribir en otra
--      academia ni en otro curso).
--   2. La API firma una URL de S3 para ESA clave; el navegador sube
--      directo a S3 (el archivo no pasa por la API).
--   3. La API revisa en S3 el tamaño y tipo reales y llama a
--      marcar_material_subido() → 'listo' (o 'procesando' si algún
--      día se convierte el video a HLS).
-- =====================================================================

-- Cuota por institución: controla el costo en un SaaS (cada academia
-- paga lo que usa, y nadie llena el bucket por accidente).
alter table public.tenants
  add column cuota_almacenamiento_bytes bigint not null default 21474836480  -- 20 GiB
    check (cuota_almacenamiento_bytes >= 0);

-- Tipos permitidos: un catálogo en una tabla (3FN), no una lista
-- repetida en el código. Cambiar un límite = un UPDATE, sin desplegar.
create table public.tipos_archivo (
  tipo_mime  text primary key,
  categoria  text not null check (categoria in ('documento', 'imagen', 'video')),
  extension  text not null check (extension ~ '^[a-z0-9]{2,5}$'),
  max_bytes  bigint not null check (max_bytes > 0)
);
insert into public.tipos_archivo (tipo_mime, categoria, extension, max_bytes) values
  ('application/pdf', 'documento', 'pdf', 52428800),
  ('application/vnd.openxmlformats-officedocument.wordprocessingml.document', 'documento', 'docx', 52428800),
  ('application/vnd.openxmlformats-officedocument.presentationml.presentation', 'documento', 'pptx', 104857600),
  ('application/vnd.openxmlformats-officedocument.spreadsheetml.sheet', 'documento', 'xlsx', 52428800),
  ('image/png', 'imagen', 'png', 10485760),
  ('image/jpeg', 'imagen', 'jpg', 10485760),
  ('image/webp', 'imagen', 'webp', 10485760),
  ('video/mp4', 'video', 'mp4', 4294967296);          -- 4 GiB
alter table public.tipos_archivo enable row level security;
create policy tipos_archivo_lectura on public.tipos_archivo for select to authenticated using (true);
grant select on public.tipos_archivo to authenticated;

create table public.materiales (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null,
  curso_id       uuid not null,
  leccion_id     uuid,                                   -- NULL = material general del curso
  titulo         text not null check (length(titulo) between 2 and 160),
  nombre_archivo text not null check (length(nombre_archivo) between 1 and 255),
  tipo_mime      text not null references public.tipos_archivo (tipo_mime),
  tamano_bytes   bigint not null check (tamano_bytes > 0),
  clave_s3       text not null unique check (clave_s3 ~ '^t/[0-9a-f-]{36}/c/[0-9a-f-]{36}/[0-9a-f-]{36}\.[a-z0-9]{2,5}$'),
  estado         text not null default 'pendiente'
                   check (estado in ('pendiente', 'procesando', 'listo', 'error')),
  duracion_seg   integer check (duracion_seg > 0),
  clave_hls      text,                                   -- para la opción completa (video en varias calidades)
  creado_por     text not null default auth.uid() references public.perfiles (usuario_id),
  creado_en      timestamptz not null default now(),
  listo_en       timestamptz,
  check (estado <> 'listo' or listo_en is not null),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade,
  foreign key (curso_id, leccion_id) references public.lecciones (curso_id, id) on delete cascade
);
create trigger materiales_heredar before insert or update of curso_id on public.materiales
  for each row execute function private.heredar_de_padre('cursos', 'curso_id');
create trigger materiales_auditar after insert or update of estado or delete on public.materiales
  for each row execute function private.auditar();

create index materiales_curso_idx on public.materiales (curso_id, leccion_id);
create index materiales_leccion_idx on public.materiales (leccion_id) where leccion_id is not null;
create index materiales_creado_por_idx on public.materiales (creado_por);
create index materiales_tipo_idx on public.materiales (tipo_mime);
-- (tenant_id, curso_id): sirve a la FK compuesta y a la suma de la cuota por academia.
create index materiales_tenant_idx on public.materiales (tenant_id, curso_id);
-- Índice PARCIAL: solo las subidas que quedaron a medias (para limpiarlas).
create index materiales_pendientes_idx on public.materiales (creado_en) where estado = 'pendiente';

alter table public.materiales enable row level security;
-- El alumno inscrito ve los materiales LISTOS de su curso; quien
-- gestiona el curso ve todos (también los pendientes y con error).
create policy materiales_select_alumno on public.materiales for select to authenticated
  using (estado = 'listo' and private.inscrito_en(curso_id));
create policy materiales_select_gestion on public.materiales for select to authenticated
  using (private.gestiona_curso(curso_id));
create policy materiales_delete on public.materiales for delete to authenticated
  using (private.gestiona_curso(curso_id));
-- Sin INSERT ni UPDATE directos: solo por las dos funciones de abajo.
grant select, delete on public.materiales to authenticated;

-- ---------------------------------------------------------------------
-- 1. Registrar: valida permiso, tipo, tamaño y cuota; decide la clave.
-- Es SECURITY DEFINER porque inserta en una tabla sin permiso directo
-- de INSERT; por eso revisa el permiso él mismo y fija search_path.
-- ---------------------------------------------------------------------
create function public.registrar_material(p_curso uuid, p_leccion uuid, p_titulo text,
                                          p_nombre_archivo text, p_tipo_mime text, p_tamano_bytes bigint)
  returns table (material_id uuid, clave_s3 text, categoria text)
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_tipo    public.tipos_archivo%rowtype;
  v_tenant  uuid;
  v_cuota   bigint;
  v_usado   bigint;
  v_id      uuid := gen_random_uuid();
  v_clave   text;
begin
  if not private.gestiona_curso(p_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  select * into v_tipo from public.tipos_archivo where tipo_mime = p_tipo_mime;
  if not found then
    raise exception 'ARCHIVO_NO_PERMITIDO' using errcode = 'P0001';
  end if;
  if p_tamano_bytes is null or p_tamano_bytes <= 0 or p_tamano_bytes > v_tipo.max_bytes then
    raise exception 'ARCHIVO_DEMASIADO_GRANDE' using errcode = 'P0001';
  end if;
  if p_leccion is not null and not exists (select 1 from public.lecciones l where l.id = p_leccion and l.curso_id = p_curso) then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;

  select c.tenant_id, t.cuota_almacenamiento_bytes into v_tenant, v_cuota
  from public.cursos c join public.tenants t on t.id = c.tenant_id where c.id = p_curso;
  -- Candado por institución: dos subidas a la vez no pasan juntas la cuota.
  perform pg_advisory_xact_lock(hashtextextended('cuota:' || v_tenant::text, 0));
  select coalesce(sum(m.tamano_bytes), 0) into v_usado
  from public.materiales m where m.tenant_id = v_tenant and m.estado <> 'error';
  if v_usado + p_tamano_bytes > v_cuota then
    raise exception 'CUOTA_EXCEDIDA' using errcode = 'P0001';
  end if;

  -- La clave la decide la base: t/<academia>/c/<curso>/<id>.<ext>.
  -- El nombre que escribió el docente NO va en la ruta (evita rutas
  -- raras, nombres con datos personales y colisiones).
  v_clave := 't/' || v_tenant || '/c/' || p_curso || '/' || v_id || '.' || v_tipo.extension;
  insert into public.materiales (id, curso_id, leccion_id, titulo, nombre_archivo, tipo_mime, tamano_bytes, clave_s3, creado_por)
  values (v_id, p_curso, p_leccion, btrim(p_titulo), btrim(p_nombre_archivo), p_tipo_mime, p_tamano_bytes, v_clave,
          (select auth.uid()));
  return query select v_id, v_clave, v_tipo.categoria;
end;
$$;
revoke all on function public.registrar_material(uuid, uuid, text, text, text, bigint) from public;
grant execute on function public.registrar_material(uuid, uuid, text, text, text, bigint) to authenticated;

-- ---------------------------------------------------------------------
-- 2. Marcar como subido, con el tamaño REAL que la API leyó en S3.
-- Si no coincide con lo declarado, queda en 'error' (alguien subió
-- otra cosa con la URL firmada).
-- ---------------------------------------------------------------------
create function public.marcar_material_subido(p_material uuid, p_tamano_real bigint, p_tipo_real text)
  returns text
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_m public.materiales%rowtype;
  v_estado text;
begin
  select * into v_m from public.materiales where id = p_material for update;
  if not found or not private.gestiona_curso(v_m.curso_id) then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  if v_m.estado <> 'pendiente' then
    return v_m.estado;  -- idempotente: llamar dos veces no cambia nada
  end if;
  if p_tamano_real is distinct from v_m.tamano_bytes or p_tipo_real is distinct from v_m.tipo_mime then
    v_estado := 'error';
  else
    v_estado := 'listo';
  end if;
  update public.materiales
  set estado = v_estado, listo_en = case when v_estado = 'listo' then now() end
  where id = p_material;
  return v_estado;
end;
$$;
revoke all on function public.marcar_material_subido(uuid, bigint, text) from public;
grant execute on function public.marcar_material_subido(uuid, bigint, text) to authenticated;

-- Uso de almacenamiento de la institución (para el panel del admin).
create function public.uso_almacenamiento(p_tenant uuid)
  returns table (usado_bytes bigint, cuota_bytes bigint, archivos bigint)
  language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.tengo_rol(p_tenant, array['admin', 'docente']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  return query
    select coalesce(sum(m.tamano_bytes) filter (where m.estado <> 'error'), 0)::bigint,
           t.cuota_almacenamiento_bytes,
           count(m.id) filter (where m.estado = 'listo')
    from public.tenants t
    left join public.materiales m on m.tenant_id = t.id
    where t.id = p_tenant
    group by t.cuota_almacenamiento_bytes;
end;
$$;
revoke all on function public.uso_almacenamiento(uuid) from public;
grant execute on function public.uso_almacenamiento(uuid) to authenticated;
