-- =====================================================================
-- Migración 1: base institucional (multitenancy)
-- ---------------------------------------------------------------------
-- Qué crea:
--   * schema private: funciones auxiliares que el Data API NO publica
--   * roles        : catálogo de roles (alumno, docente, admin)
--   * tenants      : cada institución (CARTEC u otras)
--   * perfiles     : datos visibles de cada persona (el login lo maneja Amplify Auth)
--   * membresias   : qué rol tiene cada persona en cada institución
-- Reglas que seguimos en TODAS las migraciones:
--   1. Tabla + grants + RLS + políticas van juntas en la misma migración.
--   2. Toda función nace sin permisos (revoke ... from public) y solo
--      se le da EXECUTE al rol que la necesita.
--   3. Funciones security definer: search_path = '' y nombres calificados.
-- =====================================================================

create schema if not exists private;
revoke all on schema private from public;
grant usage on schema private to anon, authenticated;

-- ---------------------------------------------------------------------
-- roles: tabla de referencia (en vez de un ENUM).
-- Ventaja: agregar un rol nuevo es un INSERT, no un ALTER TYPE.
-- ---------------------------------------------------------------------
create table public.roles (
  codigo      text primary key check (codigo ~ '^[a-z_]{3,20}$'),
  descripcion text not null
);
insert into public.roles (codigo, descripcion) values
  ('alumno',  'Se inscribe, ve lecciones, rinde evaluaciones y descarga certificados'),
  ('docente', 'Crea cursos, lecciones y evaluaciones; revisa notas'),
  ('admin',   'Gestiona usuarios, roles y reportes de la institución');

alter table public.roles enable row level security;
create policy roles_lectura on public.roles for select to anon, authenticated using (true);
grant select on public.roles to anon, authenticated;

-- ---------------------------------------------------------------------
-- tenants: una fila por institución.
-- ---------------------------------------------------------------------
create table public.tenants (
  id               uuid primary key default gen_random_uuid(),
  slug             text not null unique check (slug ~ '^[a-z0-9-]{3,40}$'),
  nombre           text not null check (length(nombre) between 2 and 120),
  registro_abierto boolean not null default false,  -- ¿cualquiera puede unirse como alumno?
  creado_en        timestamptz not null default now()
);

alter table public.tenants enable row level security;
-- El nombre y el slug de una institución son públicos (se ven en la portada).
create policy tenants_lectura on public.tenants for select to anon, authenticated using (true);
grant select (id, slug, nombre, registro_abierto) on public.tenants to anon, authenticated;

-- ---------------------------------------------------------------------
-- perfiles: 1 fila por persona. El id es el de Amplify Auth (texto),
-- por eso el tipo es text y el default es auth.uid().
-- La contraseña NO vive aquí: Amplify Auth la guarda con su propio hash.
-- ---------------------------------------------------------------------
create table public.perfiles (
  usuario_id text primary key default auth.uid(),
  nombre     text not null check (length(nombre) between 2 and 120),
  creado_en  timestamptz not null default now()
);

-- ---------------------------------------------------------------------
-- membresias: relación N:M persona <-> institución, con rol.
-- Una persona puede ser docente y admin a la vez (dos filas).
-- ---------------------------------------------------------------------
create table public.membresias (
  tenant_id  uuid not null references public.tenants (id) on delete cascade,
  usuario_id text not null references public.perfiles (usuario_id) on delete cascade,
  rol        text not null references public.roles (codigo),
  creado_en  timestamptz not null default now(),
  primary key (tenant_id, usuario_id, rol)
);
-- La PK empieza por tenant_id; las políticas buscan por usuario_id,
-- así que necesitamos un índice que empiece por usuario_id.
create index membresias_usuario_idx on public.membresias (usuario_id, tenant_id, rol);
create index membresias_rol_idx on public.membresias (rol);

-- ---------------------------------------------------------------------
-- Funciones auxiliares para las políticas (schema private).
-- Son security definer para poder leer membresias sin caer en
-- "infinite recursion detected in policy" y sin exponer la tabla.
-- ---------------------------------------------------------------------
create function private.mis_tenants() returns setof uuid
  language sql stable security definer set search_path = ''
as $$
  select distinct m.tenant_id from public.membresias m
  where m.usuario_id = (select auth.uid())
$$;

create function private.tengo_rol(p_tenant uuid, p_roles text[]) returns boolean
  language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.membresias m
    where m.tenant_id = p_tenant
      and m.usuario_id = (select auth.uid())
      and m.rol = any (p_roles)
  )
$$;

-- ¿Comparto institución con esta persona y soy docente/admin allí?
create function private.gestiono_a(p_usuario text) returns boolean
  language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1
    from public.membresias yo
    join public.membresias otro on otro.tenant_id = yo.tenant_id
    where yo.usuario_id = (select auth.uid())
      and yo.rol in ('docente', 'admin')
      and otro.usuario_id = p_usuario
  )
$$;

revoke all on function private.mis_tenants() from public;
revoke all on function private.tengo_rol(uuid, text[]) from public;
revoke all on function private.gestiono_a(text) from public;
grant execute on function private.mis_tenants() to anon, authenticated;
grant execute on function private.tengo_rol(uuid, text[]) to anon, authenticated;
grant execute on function private.gestiono_a(text) to authenticated;

-- ---------------------------------------------------------------------
-- RLS de perfiles
-- ---------------------------------------------------------------------
alter table public.perfiles enable row level security;

create policy perfiles_select on public.perfiles for select to authenticated
  using (usuario_id = (select auth.uid()) or private.gestiono_a(usuario_id));
create policy perfiles_insert on public.perfiles for insert to authenticated
  with check (usuario_id = (select auth.uid()));
create policy perfiles_update on public.perfiles for update to authenticated
  using (usuario_id = (select auth.uid()))
  with check (usuario_id = (select auth.uid()));

grant select on public.perfiles to authenticated;
grant insert (nombre), update (nombre) on public.perfiles to authenticated;

-- ---------------------------------------------------------------------
-- RLS de membresias: cada quien ve las suyas; el admin ve y gestiona
-- las de su institución.
-- ---------------------------------------------------------------------
alter table public.membresias enable row level security;

create policy membresias_select on public.membresias for select to authenticated
  using (usuario_id = (select auth.uid()) or private.tengo_rol(tenant_id, array['admin']));
create policy membresias_insert on public.membresias for insert to authenticated
  with check (private.tengo_rol(tenant_id, array['admin']));
create policy membresias_update on public.membresias for update to authenticated
  using (private.tengo_rol(tenant_id, array['admin']))
  with check (private.tengo_rol(tenant_id, array['admin']));
create policy membresias_delete on public.membresias for delete to authenticated
  using (private.tengo_rol(tenant_id, array['admin']));

grant select, insert, delete on public.membresias to authenticated;
grant update (rol) on public.membresias to authenticated;

-- ---------------------------------------------------------------------
-- RPC: unirse a una institución como alumno (solo si tiene registro
-- abierto). Crea el perfil si falta. Es idempotente: llamarla dos
-- veces no duplica nada.
-- ---------------------------------------------------------------------
create function public.unirse_a_institucion(p_slug text, p_nombre text default null)
  returns uuid
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_uid    text := (select auth.uid());
  v_tenant public.tenants%rowtype;
begin
  if v_uid is null then
    raise exception 'SIN_SESION' using errcode = '42501';
  end if;

  select * into v_tenant from public.tenants t where t.slug = p_slug;
  if not found then
    raise exception 'INSTITUCION_NO_EXISTE' using errcode = 'P0002';
  end if;

  insert into public.perfiles (usuario_id, nombre)
  values (v_uid, coalesce(nullif(btrim(p_nombre), ''), 'Alumno'))
  on conflict (usuario_id) do nothing;

  if exists (select 1 from public.membresias m
             where m.tenant_id = v_tenant.id and m.usuario_id = v_uid) then
    return v_tenant.id;              -- ya es miembro con algún rol
  end if;

  if not v_tenant.registro_abierto then
    raise exception 'REGISTRO_CERRADO' using errcode = 'P0001';
  end if;

  insert into public.membresias (tenant_id, usuario_id, rol)
  values (v_tenant.id, v_uid, 'alumno')
  on conflict do nothing;

  return v_tenant.id;
end;
$$;

revoke all on function public.unirse_a_institucion(text, text) from public;
grant execute on function public.unirse_a_institucion(text, text) to authenticated;
