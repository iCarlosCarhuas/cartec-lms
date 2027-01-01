-- =====================================================================
-- SOLO PARA PRUEBAS LOCALES CON UN POSTGRES CUALQUIERA.
-- Simula lo que el backend de Amplify ya trae: los roles anon /
-- authenticated / service_role y auth.uid() / auth.jwt().
-- NO va en migrations/: en Amplify estas piezas ya existen.
-- =====================================================================
do $$ begin
  if not exists (select 1 from pg_roles where rolname = 'anon') then create role anon nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'authenticated') then create role authenticated nologin; end if;
  if not exists (select 1 from pg_roles where rolname = 'service_role') then create role service_role nologin bypassrls; end if;
end $$;

create schema if not exists auth;
grant usage on schema auth to anon, authenticated, service_role;
grant usage on schema public to anon, authenticated, service_role;

-- Como en PostgREST: el JWT llega en la variable request.jwt.claims
create or replace function auth.jwt() returns jsonb language sql stable
as $$ select coalesce(nullif(current_setting('request.jwt.claims', true), ''), '{}')::jsonb $$;
create or replace function auth.uid() returns text language sql stable
as $$ select auth.jwt() ->> 'sub' $$;
grant execute on function auth.jwt(), auth.uid() to anon, authenticated, service_role;

-- Amplify: "una función nueva no tiene EXECUTE para anon ni authenticated"
alter default privileges revoke execute on functions from public;

-- Tabla de usuarios de Amplify Auth (solo las columnas que se pueden leer).
create table if not exists auth."user" (
  id              text primary key,
  name            text,
  email           text not null unique,
  "emailVerified" boolean not null default false,
  -- Lo agrega el plugin twoFactor de Auth.
  "twoFactorEnabled" boolean default false,
  "createdAt"     timestamptz not null default now()
);
