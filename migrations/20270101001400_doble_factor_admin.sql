-- =====================================================================
-- Doble factor obligatorio para el rol admin.
--
-- Amplify Auth (Better Auth) guarda en auth."user"."twoFactorEnabled" si
-- la cuenta tiene la app autenticadora activa. Con el plugin encendido,
-- una cuenta así SOLO abre sesión pasando el código: por eso basta con
-- mirar esa marca para saber que el admin entró con dos factores.
--
-- La regla va en private.tengo_rol, que usan la RLS y todas las funciones
-- de admin: sin doble factor, el rol admin no cuenta (el de docente sí).
-- La pantalla solo guía la activación; la base es quien lo exige.
--
-- Si la base no pudiera leer la marca (columna ausente o sin permiso),
-- private.doble_factor_activo() devuelve NULL y no se bloquea a nadie:
-- preferimos eso a dejar a la academia sin admin por un cambio de Auth.
-- =====================================================================

-- Interruptor de emergencia, solo para el dueño de la base (editor de
-- SQL): si algún día Auth falla y nadie puede activar el doble factor,
--   insert into private.seguridad_academia (tenant_id, exige_doble_factor_admin)
--   select id, false from public.tenants where slug = 'cartec'
--   on conflict (tenant_id) do update set exige_doble_factor_admin = false;
-- Sin fila, se exige.
create table private.seguridad_academia (
  tenant_id uuid primary key references public.tenants (id) on delete cascade,
  exige_doble_factor_admin boolean not null default true
);

create function private.exige_doble_factor(p_tenant uuid) returns boolean
  language sql stable security definer set search_path = ''
as $$
  select coalesce((select s.exige_doble_factor_admin from private.seguridad_academia s where s.tenant_id = p_tenant), true)
$$;
revoke all on function private.exige_doble_factor(uuid) from public;

create function private.doble_factor_activo() returns boolean
  language plpgsql stable security definer set search_path = ''
as $$
declare
  v_fila jsonb;
  v_jwt jsonb := auth.jwt();
begin
  begin
    select to_jsonb(u) into v_fila from auth."user" u where u.id = (select auth.uid());
  exception when insufficient_privilege or undefined_table or undefined_column then
    v_fila := null;
  end;
  if v_fila ? 'twoFactorEnabled' then
    return coalesce((v_fila ->> 'twoFactorEnabled')::boolean, false);
  end if;
  -- Sin la columna: por si Auth la pone en el token.
  if v_jwt ? 'twoFactorEnabled' then
    return coalesce((v_jwt ->> 'twoFactorEnabled')::boolean, false);
  end if;
  return null;
end;
$$;
revoke all on function private.doble_factor_activo() from public;
grant execute on function private.doble_factor_activo() to authenticated;

create or replace function private.tengo_rol(p_tenant uuid, p_roles text[]) returns boolean
  language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.membresias m
    where m.tenant_id = p_tenant
      and m.usuario_id = (select auth.uid())
      and m.rol = any (p_roles)
      and (m.rol <> 'alumno' or private.vence_vigente(p_tenant, m.usuario_id) is not null)
      -- El admin cuenta solo con doble factor (NULL = no se puede saber).
      and (m.rol <> 'admin' or not private.exige_doble_factor(p_tenant)
           or coalesce((select private.doble_factor_activo()), true))
  )
$$;

-- mi_contexto dice si tengo el doble factor: la app muestra la
-- activación en vez del Dashboard. Los roles siguen incluyendo 'admin'
-- para que sepa que soy admin y qué me falta.
drop function public.mi_contexto(text);
create function public.mi_contexto(p_slug text)
  returns table (tenant_id uuid, institucion text, nombre text, roles text[], acceso_vence date, doble_factor boolean)
  language sql stable security invoker set search_path = ''
as $$
  select t.id, t.nombre, p.nombre,
         coalesce(array_agg(m.rol order by m.rol)
                  filter (where m.rol is not null
                          and (m.rol <> 'alumno' or private.vence_vigente(t.id, m.usuario_id) is not null)),
                  '{}'::text[]),
         private.vence_vigente(t.id, (select auth.uid())),
         private.doble_factor_activo()
  from public.tenants t
  left join public.perfiles p on p.usuario_id = (select auth.uid())
  left join public.membresias m on m.tenant_id = t.id and m.usuario_id = (select auth.uid())
  where t.slug = p_slug
  group by t.id, t.nombre, p.nombre
$$;
revoke all on function public.mi_contexto(text) from public;
grant execute on function public.mi_contexto(text) to authenticated;
