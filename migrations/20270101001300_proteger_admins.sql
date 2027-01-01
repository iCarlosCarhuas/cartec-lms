-- =====================================================================
-- Nadie se quita a sí mismo el rol de admin, y una academia nunca queda
-- sin admin, por ningún camino (función, Data API o futuro código).
--
-- Antes la regla "último admin" vivía solo en public.quitar_rol, pero la
-- RLS de membresias también deja a un admin borrar o cambiar filas
-- directo con el Data API. Un trigger en la tabla cubre todos los
-- caminos: es la base la que decide, no la pantalla.
--
-- 1. Devuelve el rol admin a quien se lo quitó a sí mismo antes de esta
--    regla (lo dice la bitácora: actor = la misma persona).
-- 2. Trigger que rechaza ADMIN_PROPIO y ULTIMO_ADMIN.
-- 3. miembros_institucion dice qué fila soy yo, para que el Dashboard
--    no ofrezca quitarme mi propio admin.
-- =====================================================================

-- 1. Reparar: admins que se quitaron su propio rol.
--    * delete: la fila borrada era 'admin' y la borró esa misma persona.
--    * update: quitar_rol convierte el único rol en 'alumno' (rol_anterior
--      'admin'); ese 'alumno' también fue el cambio, así que se deshace.
create function private.reparar_admins_propios() returns integer
  language plpgsql security definer set search_path = ''
as $$
declare v_n integer;
begin
  with propios as (
    select distinct b.tenant_id, b.detalle ->> 'usuario_id' as usuario_id,
           b.accion = 'membresias.update' as por_update
    from public.bitacora b
    where b.entidad = 'membresias'
      and b.actor_id is not null
      and b.actor_id = b.detalle ->> 'usuario_id'
      and ((b.accion = 'membresias.delete' and b.detalle ->> 'rol' = 'admin')
        or (b.accion = 'membresias.update' and b.detalle ->> 'rol_anterior' = 'admin'
            and b.detalle ->> 'rol' <> 'admin'))
  ),
  a_reparar as (
    select p.* from propios p
    where exists (select 1 from auth."user" u where u.id = p.usuario_id)
      and exists (select 1 from public.tenants t where t.id = p.tenant_id)
      and not exists (select 1 from public.membresias m
                      where m.tenant_id = p.tenant_id and m.usuario_id = p.usuario_id and m.rol = 'admin')
  ),
  convertidas as (
    -- El caso update: la fila 'alumno' que dejó quitar_rol vuelve a 'admin'.
    update public.membresias m set rol = 'admin'
    from a_reparar r
    where r.por_update and m.tenant_id = r.tenant_id and m.usuario_id = r.usuario_id and m.rol = 'alumno'
    returning m.tenant_id, m.usuario_id
  )
  insert into public.membresias (tenant_id, usuario_id, rol)
  select r.tenant_id, r.usuario_id, 'admin' from a_reparar r
  where not exists (select 1 from convertidas c where c.tenant_id = r.tenant_id and c.usuario_id = r.usuario_id)
  on conflict (tenant_id, usuario_id, rol) do nothing;
  get diagnostics v_n = row_count;
  return v_n;
end;
$$;
revoke all on function private.reparar_admins_propios() from public;
select private.reparar_admins_propios();

-- 2. La regla en la tabla.
--    Sin sesión (auth.uid() nulo) es el dueño de la base: una migración o
--    el editor de SQL. Ese camino queda libre para reparar a mano.
create function private.proteger_admins() returns trigger
  language plpgsql security definer set search_path = ''
as $$
declare
  v_yo text := (select auth.uid());
begin
  if v_yo is null then
    return coalesce(new, old);
  end if;
  -- Solo importa cuando una fila 'admin' deja de serlo.
  if old.rol <> 'admin' or (tg_op = 'UPDATE' and new.rol = 'admin') then
    return coalesce(new, old);
  end if;
  -- La academia se está borrando entera (cascada): nada que proteger.
  if not exists (select 1 from public.tenants t where t.id = old.tenant_id) then
    return coalesce(new, old);
  end if;
  if old.usuario_id = v_yo then
    raise exception 'ADMIN_PROPIO' using errcode = 'P0001',
      hint = 'Otro admin de la academia tiene que quitarte el rol.';
  end if;
  -- Mismo candado que quitar_rol: dos cambios a la vez no dejan la
  -- academia sin admin.
  perform pg_advisory_xact_lock(hashtextextended('tenant:' || old.tenant_id::text, 0));
  if not exists (select 1 from public.membresias m
                 where m.tenant_id = old.tenant_id and m.rol = 'admin' and m.usuario_id <> old.usuario_id) then
    raise exception 'ULTIMO_ADMIN' using errcode = 'P0001';
  end if;
  return coalesce(new, old);
end;
$$;
revoke all on function private.proteger_admins() from public;

create trigger membresias_proteger_admins
  before delete or update of rol on public.membresias
  for each row execute function private.proteger_admins();

-- quitar_rol avisa primero el caso propio, con el mismo código.
create or replace function public.quitar_rol(p_tenant uuid, p_usuario text, p_rol text)
  returns void
  language plpgsql volatile security invoker set search_path = ''
as $$
begin
  if not private.tengo_rol(p_tenant, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if p_rol = 'admin' and p_usuario = (select auth.uid()) then
    raise exception 'ADMIN_PROPIO' using errcode = 'P0001';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('tenant:' || p_tenant::text, 0));
  if p_rol = 'admin' and (select count(*) from public.membresias
                          where tenant_id = p_tenant and rol = 'admin' and usuario_id <> p_usuario) = 0 then
    raise exception 'ULTIMO_ADMIN' using errcode = 'P0001';
  end if;
  if (select count(*) from public.membresias where tenant_id = p_tenant and usuario_id = p_usuario) = 1
     and exists (select 1 from public.membresias where tenant_id = p_tenant and usuario_id = p_usuario and rol = p_rol) then
    -- Su único rol: lo dejamos como alumno para no borrarlo de la institución por accidente.
    update public.membresias set rol = 'alumno'
    where tenant_id = p_tenant and usuario_id = p_usuario and rol = p_rol and p_rol <> 'alumno';
    return;
  end if;
  delete from public.membresias where tenant_id = p_tenant and usuario_id = p_usuario and rol = p_rol;
end;
$$;

-- 3. miembros_institucion: es_yo para la pantalla.
drop function public.miembros_institucion(uuid);
create function public.miembros_institucion(p_tenant uuid)
  returns table (usuario_id text, nombre text, roles text[], desde timestamptz, es_yo boolean)
  language plpgsql stable security invoker set search_path = ''
as $$
begin
  if not private.tengo_rol(p_tenant, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  return query
    select m.usuario_id, coalesce(pf.nombre, 'Sin nombre'),
           array_agg(m.rol order by m.rol), min(m.creado_en),
           m.usuario_id = (select auth.uid())
    from public.membresias m
    left join public.perfiles pf on pf.usuario_id = m.usuario_id
    where m.tenant_id = p_tenant
    group by m.usuario_id, pf.nombre
    order by pf.nombre nulls last;
end;
$$;
revoke all on function public.miembros_institucion(uuid) from public;
grant execute on function public.miembros_institucion(uuid) to authenticated;
