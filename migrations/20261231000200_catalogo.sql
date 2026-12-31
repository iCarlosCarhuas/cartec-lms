-- =====================================================================
-- Migración 2: catálogo (categorías, cursos, módulos, lecciones)
-- ---------------------------------------------------------------------
-- Idea clave: "redundancia controlada".
--   Cada tabla hija repite tenant_id (y a veces curso_id). En 3FN pura
--   eso sería una dependencia transitiva, pero aquí la repetimos A
--   PROPÓSITO y la blindamos con CLAVES FORÁNEAS COMPUESTAS:
--     (tenant_id, curso_id) -> cursos (tenant_id, id)
--   Así el valor repetido NUNCA puede contradecir al padre, y ganamos:
--     * políticas RLS simples y rápidas (sin JOINs por fila),
--     * integridad declarativa (una lección no puede caer en un módulo
--       de otro curso; un curso no puede usar una categoría de otra
--       institución),
--     * la opción de particionar por tenant_id en el futuro.
--   El cliente no envía tenant_id: un trigger lo copia del padre.
-- =====================================================================

-- Trigger genérico: copia tenant_id (y curso_id si se pide) desde la
-- tabla padre. Argumentos: tabla_padre, columna_fk [, copiar_curso].
-- Siempre sobrescribe lo que mande el cliente: así no se puede "colar"
-- una fila en otra institución.
create function private.heredar_de_padre() returns trigger
  language plpgsql security definer set search_path = ''
as $$
declare
  v_padre   text := tg_argv[0];
  v_columna text := tg_argv[1];
  v_id      uuid := (to_jsonb(new) ->> v_columna)::uuid;
  v_tenant  uuid;
  v_curso   uuid;
begin
  if tg_nargs > 2 and tg_argv[2] = 'curso' then
    execute format('select tenant_id, curso_id from public.%I where id = $1', v_padre)
      into v_tenant, v_curso using v_id;
    new := jsonb_populate_record(new, jsonb_build_object('tenant_id', v_tenant, 'curso_id', v_curso));
  else
    execute format('select tenant_id from public.%I where id = $1', v_padre)
      into v_tenant using v_id;
    new := jsonb_populate_record(new, jsonb_build_object('tenant_id', v_tenant));
  end if;
  return new;
end;
$$;
revoke all on function private.heredar_de_padre() from public;

-- Mantiene actualizado_en
create function private.tocar_actualizado() returns trigger
  language plpgsql set search_path = ''
as $$ begin new.actualizado_en := now(); return new; end; $$;
revoke all on function private.tocar_actualizado() from public;

-- ---------------------------------------------------------------------
-- categorias (Ciencia, Matemática, Física...) por institución
-- ---------------------------------------------------------------------
create table public.categorias (
  id        uuid primary key default gen_random_uuid(),
  tenant_id uuid not null references public.tenants (id) on delete cascade,
  nombre    text not null check (length(nombre) between 2 and 60),
  unique (tenant_id, nombre),
  unique (tenant_id, id)            -- destino de FKs compuestas
);

-- ---------------------------------------------------------------------
-- cursos
-- ---------------------------------------------------------------------
create table public.cursos (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null references public.tenants (id) on delete cascade,
  categoria_id   uuid,
  docente_id     text not null default auth.uid() references public.perfiles (usuario_id),
  titulo         text not null check (length(titulo) between 3 and 120),
  descripcion    text not null default '' check (length(descripcion) <= 2000),
  estado         text not null default 'borrador'
                   check (estado in ('borrador', 'publicado', 'archivado')),
  publicado_en   timestamptz,
  creado_en      timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  -- Búsqueda de texto completo en español, calculada por la base.
  busqueda       tsvector generated always as (
                   to_tsvector('spanish', titulo || ' ' || descripcion)) stored,
  unique (tenant_id, id),
  constraint cursos_categoria_misma_institucion
    foreign key (tenant_id, categoria_id) references public.categorias (tenant_id, id),
  constraint cursos_publicado_con_fecha
    check (estado <> 'publicado' or publicado_en is not null)
);
create index cursos_categoria_idx on public.cursos (tenant_id, categoria_id);
create index cursos_docente_idx   on public.cursos (docente_id);
-- Índice parcial: el catálogo público solo mira cursos publicados.
create index cursos_publicados_idx on public.cursos (tenant_id, titulo) where estado = 'publicado';
create index cursos_busqueda_idx   on public.cursos using gin (busqueda);

create function private.fijar_publicado_en() returns trigger
  language plpgsql set search_path = ''
as $$
begin
  if new.estado = 'publicado' and new.publicado_en is null then
    new.publicado_en := now();
  end if;
  return new;
end;
$$;
revoke all on function private.fijar_publicado_en() from public;

create trigger cursos_publicado before insert or update of estado on public.cursos
  for each row execute function private.fijar_publicado_en();
create trigger cursos_actualizado before update on public.cursos
  for each row execute function private.tocar_actualizado();

-- ---------------------------------------------------------------------
-- modulos
-- ---------------------------------------------------------------------
create table public.modulos (
  id        uuid primary key default gen_random_uuid(),
  tenant_id uuid not null,
  curso_id  uuid not null,
  titulo    text not null check (length(titulo) between 2 and 120),
  orden     smallint not null check (orden > 0),
  unique (curso_id, orden) deferrable initially immediate,  -- reordenar en una transacción
  unique (curso_id, id),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade
);
create index modulos_tenant_curso_idx on public.modulos (tenant_id, curso_id);
create trigger modulos_heredar before insert or update of curso_id on public.modulos
  for each row execute function private.heredar_de_padre('cursos', 'curso_id');

-- ---------------------------------------------------------------------
-- lecciones (lo público: título, tipo, duración, orden)
-- ---------------------------------------------------------------------
create table public.lecciones (
  id           uuid primary key default gen_random_uuid(),
  tenant_id    uuid not null,
  curso_id     uuid not null,
  modulo_id    uuid not null,
  titulo       text not null check (length(titulo) between 2 and 160),
  tipo         text not null check (tipo in ('video', 'texto', 'archivo')),
  duracion_min smallint check (duracion_min between 1 and 600),
  orden        smallint not null check (orden > 0),
  unique (modulo_id, orden) deferrable initially immediate,
  unique (curso_id, id),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade,
  -- La lección y su módulo pertenecen al MISMO curso: lo garantiza la FK.
  foreign key (curso_id, modulo_id) references public.modulos (curso_id, id) on delete cascade
);
create index lecciones_tenant_curso_idx on public.lecciones (tenant_id, curso_id);
create index lecciones_modulo_idx on public.lecciones (curso_id, modulo_id);
create trigger lecciones_heredar before insert or update of modulo_id on public.lecciones
  for each row execute function private.heredar_de_padre('modulos', 'modulo_id', 'curso');

-- ---------------------------------------------------------------------
-- contenidos_leccion: el contenido "de pago" vive en otra tabla 1:1.
-- Partición vertical: los títulos son públicos (temario), el cuerpo
-- solo lo ven los inscritos. Con RLS por fila es más simple separar
-- las tablas que pelear con permisos por columna.
-- ---------------------------------------------------------------------
create table public.contenidos_leccion (
  leccion_id    uuid primary key,
  tenant_id     uuid not null,
  curso_id      uuid not null,
  cuerpo        text not null default '' check (length(cuerpo) <= 100000),  -- Markdown
  -- Video externo: solo dominios permitidos (OWASP A10, nunca URLs libres).
  url_video     text check (url_video ~ '^https://(www\.youtube\.com/embed/|youtu\.be/|player\.vimeo\.com/video/)[A-Za-z0-9_?=&/-]{1,200}$'),
  -- Archivo propio: guardamos la CLAVE del objeto (S3), no una URL.
  -- La URL firmada que caduca se genera en el backend al momento.
  recurso_clave text check (recurso_clave ~ '^[A-Za-z0-9/_.-]{1,512}$' and recurso_clave !~ '\.\.'),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade,
  foreign key (curso_id, leccion_id) references public.lecciones (curso_id, id) on delete cascade
);
create index contenidos_tenant_curso_idx on public.contenidos_leccion (tenant_id, curso_id);
create index contenidos_curso_leccion_idx on public.contenidos_leccion (curso_id, leccion_id);
create trigger contenidos_heredar before insert or update of leccion_id on public.contenidos_leccion
  for each row execute function private.heredar_de_padre('lecciones', 'leccion_id', 'curso');

-- ---------------------------------------------------------------------
-- Funciones auxiliares de cursos
-- ---------------------------------------------------------------------
create function private.curso_publicado(p_curso uuid) returns boolean
  language sql stable security definer set search_path = ''
as $$ select exists (select 1 from public.cursos c where c.id = p_curso and c.estado = 'publicado') $$;

-- Docente dueño del curso, o admin de su institución.
create function private.gestiona_curso(p_curso uuid) returns boolean
  language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.cursos c
    where c.id = p_curso
      and (c.docente_id = (select auth.uid())
           or private.tengo_rol(c.tenant_id, array['admin']))
  )
$$;

revoke all on function private.curso_publicado(uuid) from public;
revoke all on function private.gestiona_curso(uuid) from public;
grant execute on function private.curso_publicado(uuid) to anon, authenticated;
grant execute on function private.gestiona_curso(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------
alter table public.categorias enable row level security;
create policy categorias_select on public.categorias for select to anon, authenticated using (true);
create policy categorias_insert on public.categorias for insert to authenticated
  with check (private.tengo_rol(tenant_id, array['admin', 'docente']));
create policy categorias_update on public.categorias for update to authenticated
  using (private.tengo_rol(tenant_id, array['admin']))
  with check (private.tengo_rol(tenant_id, array['admin']));
create policy categorias_delete on public.categorias for delete to authenticated
  using (private.tengo_rol(tenant_id, array['admin']));
grant select on public.categorias to anon, authenticated;
grant insert (tenant_id, nombre), update (nombre), delete on public.categorias to authenticated;

alter table public.cursos enable row level security;
create policy cursos_select_publicados on public.cursos for select to anon, authenticated
  using (estado = 'publicado');
create policy cursos_select_gestion on public.cursos for select to authenticated
  using (docente_id = (select auth.uid()) or private.tengo_rol(tenant_id, array['admin']));
create policy cursos_insert on public.cursos for insert to authenticated
  with check (
    private.tengo_rol(tenant_id, array['admin'])
    or (docente_id = (select auth.uid()) and private.tengo_rol(tenant_id, array['docente']))
  );
create policy cursos_update on public.cursos for update to authenticated
  using (docente_id = (select auth.uid()) or private.tengo_rol(tenant_id, array['admin']))
  with check (docente_id = (select auth.uid()) or private.tengo_rol(tenant_id, array['admin']));
create policy cursos_delete on public.cursos for delete to authenticated
  using (private.tengo_rol(tenant_id, array['admin']));
grant select (id, tenant_id, categoria_id, docente_id, titulo, descripcion, estado,
              publicado_en, creado_en, actualizado_en, busqueda)
  on public.cursos to anon, authenticated;
grant insert (tenant_id, categoria_id, docente_id, titulo, descripcion, estado),
      update (categoria_id, titulo, descripcion, estado),
      delete
  on public.cursos to authenticated;

alter table public.modulos enable row level security;
create policy modulos_select on public.modulos for select to anon, authenticated
  using (private.curso_publicado(curso_id));
create policy modulos_select_gestion on public.modulos for select to authenticated
  using (private.gestiona_curso(curso_id));
create policy modulos_insert on public.modulos for insert to authenticated
  with check (private.gestiona_curso(curso_id));
create policy modulos_update on public.modulos for update to authenticated
  using (private.gestiona_curso(curso_id)) with check (private.gestiona_curso(curso_id));
create policy modulos_delete on public.modulos for delete to authenticated
  using (private.gestiona_curso(curso_id));
grant select on public.modulos to anon, authenticated;
grant insert (curso_id, titulo, orden), update (titulo, orden), delete on public.modulos to authenticated;

alter table public.lecciones enable row level security;
create policy lecciones_select on public.lecciones for select to anon, authenticated
  using (private.curso_publicado(curso_id));
create policy lecciones_select_gestion on public.lecciones for select to authenticated
  using (private.gestiona_curso(curso_id));
create policy lecciones_insert on public.lecciones for insert to authenticated
  with check (private.gestiona_curso(curso_id));
create policy lecciones_update on public.lecciones for update to authenticated
  using (private.gestiona_curso(curso_id)) with check (private.gestiona_curso(curso_id));
create policy lecciones_delete on public.lecciones for delete to authenticated
  using (private.gestiona_curso(curso_id));
grant select on public.lecciones to anon, authenticated;
grant insert (modulo_id, titulo, tipo, duracion_min, orden),
      update (titulo, tipo, duracion_min, orden),
      delete
  on public.lecciones to authenticated;

-- contenidos_leccion: RLS activa aquí; las políticas de lectura para
-- alumnos se crean en la migración 3 (necesitan la tabla inscripciones).
alter table public.contenidos_leccion enable row level security;
create policy contenidos_gestion_select on public.contenidos_leccion for select to authenticated
  using (private.gestiona_curso(curso_id));
create policy contenidos_insert on public.contenidos_leccion for insert to authenticated
  with check (private.gestiona_curso(curso_id));
create policy contenidos_update on public.contenidos_leccion for update to authenticated
  using (private.gestiona_curso(curso_id)) with check (private.gestiona_curso(curso_id));
create policy contenidos_delete on public.contenidos_leccion for delete to authenticated
  using (private.gestiona_curso(curso_id));
grant select (leccion_id, curso_id, cuerpo, url_video, recurso_clave) on public.contenidos_leccion to authenticated;
grant insert (leccion_id, cuerpo, url_video, recurso_clave),
      update (cuerpo, url_video, recurso_clave),
      delete
  on public.contenidos_leccion to authenticated;
