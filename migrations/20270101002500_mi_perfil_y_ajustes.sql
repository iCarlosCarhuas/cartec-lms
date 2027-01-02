-- Mi perfil y Ajustes, para todos los roles.
--
-- * perfiles gana teléfono, foto y preferencias. La foto se guarda como
--   imagen pequeña (JPEG/PNG/WebP en base64, máx. ~90 KB, la app la achica antes) dentro de la
--   fila: sin bucket ni costo extra, y solo la ve quien ya puede ver el
--   perfil. El teléfono y la foto no se leen directo de la tabla: solo por
--   las funciones de abajo (OWASP A01: mínimo necesario).
-- * Preferencias: tema (sistema, claro, oscuro), idioma (hoy solo "es") y
--   avisos dentro del aula. Lista cerrada: cualquier otra llave se rechaza.
-- * El correo no se cambia aquí: es el que la academia registró al dar el
--   acceso (lo cambia el admin en el Dashboard).

alter table public.perfiles
  add column telefono text check (telefono is null or telefono ~ '^\+?[0-9 ]{6,20}$'),
  add column foto text check (foto is null or (length(foto) <= 120000
                                              and foto ~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$')),
  add column preferencias jsonb not null default '{}'::jsonb check (jsonb_typeof(preferencias) = 'object');

-- Lectura directa solo de lo público del perfil.
revoke select on public.perfiles from authenticated;
grant select (usuario_id, nombre, creado_en) on public.perfiles to authenticated;

create function private.preferencias_validas(p jsonb) returns jsonb
  language plpgsql immutable set search_path = ''
as $$
declare k text;
begin
  if p is null or jsonb_typeof(p) <> 'object' then
    raise exception 'PREFERENCIA_INVALIDA' using errcode = 'P0001';
  end if;
  for k in select jsonb_object_keys(p) loop
    if k not in ('tema', 'idioma', 'avisos_acceso', 'avisos_clases') then
      raise exception 'PREFERENCIA_INVALIDA' using errcode = 'P0001';
    end if;
  end loop;
  if p ? 'tema' and (p ->> 'tema') not in ('sistema', 'claro', 'oscuro') then
    raise exception 'PREFERENCIA_INVALIDA' using errcode = 'P0001';
  end if;
  if p ? 'idioma' and (p ->> 'idioma') <> 'es' then
    raise exception 'PREFERENCIA_INVALIDA' using errcode = 'P0001';
  end if;
  if (p ? 'avisos_acceso' and jsonb_typeof(p -> 'avisos_acceso') <> 'boolean')
     or (p ? 'avisos_clases' and jsonb_typeof(p -> 'avisos_clases') <> 'boolean') then
    raise exception 'PREFERENCIA_INVALIDA' using errcode = 'P0001';
  end if;
  return p;
end $$;
revoke all on function private.preferencias_validas(jsonb) from public;

-- Todo lo de "Mi perfil" en una lectura.
create function public.mi_perfil(p_tenant uuid) returns jsonb
  language plpgsql stable security definer set search_path = ''
as $$
declare
  v_yo text := (select auth.uid());
  v jsonb;
begin
  if v_yo is null then
    raise exception 'NO_AUTORIZADO' using errcode = 'P0001';
  end if;
  select jsonb_build_object(
           'nombre', p.nombre,
           'email', (select c.email from private.mi_correo() c),
           'telefono', p.telefono,
           'foto', p.foto,
           'preferencias', jsonb_build_object('tema', 'sistema', 'idioma', 'es', 'avisos_acceso', true, 'avisos_clases', true)
                           || p.preferencias,
           'codigo', (select a.codigo from public.alumnos_autorizados a
                       where a.tenant_id = p_tenant and a.usuario_id = v_yo limit 1),
           'roles', coalesce((select jsonb_agg(m.rol order by m.rol) from public.membresias m
                               where m.tenant_id = p_tenant and m.usuario_id = v_yo), '[]'::jsonb),
           'desde', p.creado_en)
    into v
    from public.perfiles p where p.usuario_id = v_yo;
  if v is null then
    raise exception 'NO_ENCONTRADO' using errcode = 'P0001';
  end if;
  return v;
end $$;
revoke all on function public.mi_perfil(uuid) from public;
grant execute on function public.mi_perfil(uuid) to authenticated;

create function public.guardar_mi_perfil(p_nombre text, p_telefono text) returns void
  language plpgsql security definer set search_path = ''
as $$
declare v_tel text := nullif(regexp_replace(btrim(coalesce(p_telefono, '')), '\s+', ' ', 'g'), '');
begin
  if (select auth.uid()) is null then
    raise exception 'NO_AUTORIZADO' using errcode = 'P0001';
  end if;
  if length(btrim(coalesce(p_nombre, ''))) not between 2 and 120 then
    raise exception 'NOMBRE_INVALIDO' using errcode = 'P0001';
  end if;
  if v_tel is not null and v_tel !~ '^\+?[0-9 ]{6,20}$' then
    raise exception 'TELEFONO_INVALIDO' using errcode = 'P0001';
  end if;
  update public.perfiles set nombre = btrim(p_nombre), telefono = v_tel where usuario_id = (select auth.uid());
end $$;
revoke all on function public.guardar_mi_perfil(text, text) from public;
grant execute on function public.guardar_mi_perfil(text, text) to authenticated;

create function public.guardar_mi_foto(p_foto text) returns void
  language plpgsql security definer set search_path = ''
as $$
begin
  if (select auth.uid()) is null then
    raise exception 'NO_AUTORIZADO' using errcode = 'P0001';
  end if;
  if p_foto is not null and (length(p_foto) > 120000
        or p_foto !~ '^data:image/(jpeg|png|webp);base64,[A-Za-z0-9+/=]+$') then
    raise exception 'FOTO_INVALIDA' using errcode = 'P0001';
  end if;
  update public.perfiles set foto = p_foto where usuario_id = (select auth.uid());
end $$;
revoke all on function public.guardar_mi_foto(text) from public;
grant execute on function public.guardar_mi_foto(text) to authenticated;

create function public.guardar_preferencias(p_preferencias jsonb) returns jsonb
  language plpgsql security definer set search_path = ''
as $$
declare v jsonb;
begin
  if (select auth.uid()) is null then
    raise exception 'NO_AUTORIZADO' using errcode = 'P0001';
  end if;
  update public.perfiles set preferencias = preferencias || private.preferencias_validas(p_preferencias)
   where usuario_id = (select auth.uid())
   returning preferencias into v;
  return v;
end $$;
revoke all on function public.guardar_preferencias(jsonb) from public;
grant execute on function public.guardar_preferencias(jsonb) to authenticated;
