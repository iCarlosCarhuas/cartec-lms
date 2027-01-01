-- =====================================================================
-- 10. Acceso solo para correos AUTORIZADOS por la academia.
--
-- Flujo (lo definió la academia):
--   1. La persona paga (fuera del LMS).
--   2. La academia le pide sus datos.
--   3. Un admin los ingresa en /cartec-dashboard: correo, nombre, plan,
--      desde cuándo y el pago recibido.
--   4. Queda guardado aquí como ALUMNO AUTORIZADO con su SUSCRIPCIÓN.
--   5. Recién ahí esa persona puede crear su cuenta con ESE correo,
--      verificarlo y entrar. Cualquier otro correo recibe "no tienes
--      acceso". El acceso vence con su fecha (se corta solo, sin ningún
--      proceso nocturno) o cuando el admin lo revoca.
--
-- Modelo en 3FN, listo para una pasarela de pago futura:
--   planes (qué se vende)
--   alumnos_autorizados (a quién: el correo; se enlaza con su cuenta de
--                        Auth la primera vez que entra)
--   suscripciones (periodos: desde, hasta)  N—1 alumnos_autorizados
--   pagos (cuánto, cómo, quién lo registró) N—1 suscripciones
--   "Vigente", "por vencer" y "vencida" NO se guardan: se calculan con la
--   fecha (un dato derivado guardado se desincroniza).
--
-- Seguridad: el correo con el que se compara sale de Amplify Auth (ya
-- verificado), NUNCA de un parámetro: así nadie puede "reclamar" el
-- acceso de otra persona llamando a la función con su correo.
-- =====================================================================

comment on column public.tenants.registro_abierto is
  'Ya no se usa para el acceso: desde la migración 10 solo entran correos autorizados';

-- Hoy, en la hora de la academia (Lima). "Vence el 31" = entra todo el 31.
create function private.hoy() returns date
  language sql stable set search_path = ''
as $$ select (now() at time zone 'America/Lima')::date $$;
grant execute on function private.hoy() to anon, authenticated;

-- Correo (en minúsculas) y si está verificado, de quien llama, leído de
-- Amplify Auth. Si la tabla no se pudiera leer, usa el del token (lo
-- firma Auth). Nunca de lo que mande la app.
create function private.mi_correo(out email text, out verificado boolean)
  language plpgsql stable security definer set search_path = ''
as $$
begin
  select lower(u.email), u."emailVerified" into email, verificado
  from auth."user" u where u.id = (select auth.uid());
exception when insufficient_privilege or undefined_table then
  email := lower(nullif((select auth.jwt()) ->> 'email', ''));
  verificado := coalesce(((select auth.jwt()) ->> 'email_verified')::boolean, email is not null);
end;
$$;
revoke all on function private.mi_correo() from public;

-- Correo válido y normalizado (o error de validación).
create function private.correo_normalizado(p_email text) returns text
  language plpgsql immutable set search_path = ''
as $$
declare v text := lower(btrim(coalesce(p_email, '')));
begin
  if length(v) > 254 or v !~ '^[^@\s]+@[^@\s]+\.[^@\s]+$' then
    raise exception 'CORREO_INVALIDO' using errcode = '22023';
  end if;
  return v;
end;
$$;

-- ---------------------------------------------------------------------
-- Planes: lo que la academia vende (mensual, ciclo, anual...).
-- ---------------------------------------------------------------------
create table public.planes (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null references public.tenants (id) on delete cascade,
  nombre          text not null check (length(btrim(nombre)) between 2 and 60),
  duracion_dias   integer not null check (duracion_dias between 1 and 1825),
  precio_centimos integer not null check (precio_centimos between 0 and 100000000),
  moneda          text not null default 'PEN' check (moneda ~ '^[A-Z]{3}$'),
  activo          boolean not null default true,
  creado_en       timestamptz not null default now(),
  unique (tenant_id, nombre),
  unique (id, tenant_id)          -- para la FK compuesta de suscripciones
);

alter table public.planes enable row level security;
create policy planes_admin_select on public.planes for select to authenticated
  using (private.tengo_rol(tenant_id, array['admin']));
create policy planes_admin_insert on public.planes for insert to authenticated
  with check (private.tengo_rol(tenant_id, array['admin']));
create policy planes_admin_update on public.planes for update to authenticated
  using (private.tengo_rol(tenant_id, array['admin']))
  with check (private.tengo_rol(tenant_id, array['admin']));
grant select on public.planes to authenticated;
grant insert (tenant_id, nombre, duracion_dias, precio_centimos, moneda),
      update (nombre, activo) on public.planes to authenticated;

-- ---------------------------------------------------------------------
-- Alumnos autorizados: un correo por institución.
-- ---------------------------------------------------------------------
create table public.alumnos_autorizados (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null references public.tenants (id) on delete cascade,
  email          text not null check (email = lower(email) and length(email) <= 254),
  nombre         text not null check (length(btrim(nombre)) between 2 and 120),
  -- Se llena la primera vez que la persona entra con ese correo.
  usuario_id     text references public.perfiles (usuario_id) on delete set null,
  revocado_en    timestamptz,
  motivo_revocacion text check (motivo_revocacion is null or length(motivo_revocacion) <= 300),
  creado_por     text references public.perfiles (usuario_id) on delete set null,
  creado_en      timestamptz not null default now(),
  unique (tenant_id, email),
  unique (tenant_id, usuario_id)
);
create index autorizados_usuario_idx on public.alumnos_autorizados (usuario_id);
create index autorizados_creador_idx on public.alumnos_autorizados (creado_por);

alter table public.alumnos_autorizados enable row level security;
create policy autorizados_select on public.alumnos_autorizados for select to authenticated
  using (usuario_id = (select auth.uid()) or private.tengo_rol(tenant_id, array['admin']));
-- Sin insert/update directos: solo por las funciones de abajo.
grant select on public.alumnos_autorizados to authenticated;

-- ---------------------------------------------------------------------
-- Suscripciones: un periodo de acceso. Renovar = una fila nueva, así
-- queda el historial completo.
-- ---------------------------------------------------------------------
create table public.suscripciones (
  id            uuid primary key default gen_random_uuid(),
  tenant_id     uuid not null references public.tenants (id) on delete cascade,
  autorizado_id uuid not null references public.alumnos_autorizados (id) on delete cascade,
  plan_id       uuid not null,
  inicio        date not null,
  vence         date not null,                -- último día con acceso, incluido
  cancelada_en  timestamptz,
  creada_por    text references public.perfiles (usuario_id) on delete set null,
  creada_en     timestamptz not null default now(),
  foreign key (plan_id, tenant_id) references public.planes (id, tenant_id),
  check (vence >= inicio)
);
-- "¿Tiene una vigente?" se pregunta en cada petición: índice justo para eso.
create index suscripciones_vigencia_idx on public.suscripciones (autorizado_id, vence desc) where cancelada_en is null;
create index suscripciones_tenant_idx on public.suscripciones (tenant_id, vence);
create index suscripciones_plan_idx on public.suscripciones (plan_id, tenant_id);
create index suscripciones_creador_idx on public.suscripciones (creada_por);

alter table public.suscripciones enable row level security;
create policy suscripciones_select on public.suscripciones for select to authenticated
  using (private.tengo_rol(tenant_id, array['admin'])
         or exists (select 1 from public.alumnos_autorizados a
                    where a.id = autorizado_id and a.usuario_id = (select auth.uid())));
grant select on public.suscripciones to authenticated;

-- ---------------------------------------------------------------------
-- Pagos: hoy los registra a mano el admin (efectivo, Yape...). Mañana
-- una pasarela insertaría filas con origen 'pasarela' y su id de cobro.
-- ---------------------------------------------------------------------
create table public.pagos (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null references public.tenants (id) on delete cascade,
  suscripcion_id  uuid not null references public.suscripciones (id) on delete cascade,
  monto_centimos  integer not null check (monto_centimos between 0 and 100000000),
  moneda          text not null check (moneda ~ '^[A-Z]{3}$'),
  metodo          text not null check (metodo in ('efectivo', 'transferencia', 'yape', 'plin', 'tarjeta', 'otro')),
  referencia      text check (referencia is null or length(referencia) <= 120),
  origen          text not null default 'manual' check (origen in ('manual', 'pasarela')),
  proveedor       text,                     -- p. ej. 'culqi', 'mercadopago' (futuro)
  id_externo      text,                     -- id del cobro en la pasarela
  pagado_en       timestamptz not null default now(),
  registrado_por  text references public.perfiles (usuario_id) on delete set null,
  unique (proveedor, id_externo),           -- un cobro de la pasarela no se registra dos veces
  check ((origen = 'pasarela') = (proveedor is not null and id_externo is not null))
);
create index pagos_suscripcion_idx on public.pagos (suscripcion_id);
create index pagos_caja_idx on public.pagos (tenant_id, pagado_en desc);   -- historial de caja
create index pagos_registrador_idx on public.pagos (registrado_por);

alter table public.pagos enable row level security;
create policy pagos_select on public.pagos for select to authenticated
  using (private.tengo_rol(tenant_id, array['admin']));
grant select on public.pagos to authenticated;

-- Auditoría (misma función de la migración 5).
create trigger autorizados_auditar after insert or update on public.alumnos_autorizados
  for each row execute function private.auditar();
create trigger suscripciones_auditar after insert or update on public.suscripciones
  for each row execute function private.auditar();
create trigger pagos_auditar after insert on public.pagos
  for each row execute function private.auditar();
create trigger planes_auditar after insert or update on public.planes
  for each row execute function private.auditar();

-- ---------------------------------------------------------------------
-- La regla de acceso. Docente y admin siempre entran; el alumno, solo si
-- su correo está autorizado, no revocado, y con un periodo vigente hoy.
-- ---------------------------------------------------------------------
create function private.vence_vigente(p_tenant uuid, p_usuario text) returns date
  language sql stable security definer set search_path = ''
as $$
  select max(s.vence)
  from public.alumnos_autorizados a
  join public.suscripciones s on s.autorizado_id = a.id and s.cancelada_en is null
  where a.tenant_id = p_tenant and a.usuario_id = p_usuario and a.revocado_en is null
    and private.hoy() between s.inicio and s.vence
$$;
revoke all on function private.vence_vigente(uuid, text) from public;
grant execute on function private.vence_vigente(uuid, text) to authenticated;

create function private.tengo_acceso(p_tenant uuid) returns boolean
  language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.membresias m
    where m.tenant_id = p_tenant and m.usuario_id = (select auth.uid())
      and (m.rol <> 'alumno' or private.vence_vigente(p_tenant, m.usuario_id) is not null)
  )
$$;
revoke all on function private.tengo_acceso(uuid) from public;
grant execute on function private.tengo_acceso(uuid) to anon, authenticated;

-- Las 4 funciones que usan TODAS las políticas ahora respetan el acceso.
-- Así el corte al vencer o al revocar llega a cada tabla sin tocarlas.
create or replace function private.mis_tenants() returns setof uuid
  language sql stable security definer set search_path = ''
as $$
  select distinct m.tenant_id from public.membresias m
  where m.usuario_id = (select auth.uid())
    and (m.rol <> 'alumno' or private.vence_vigente(m.tenant_id, m.usuario_id) is not null)
$$;

create or replace function private.tengo_rol(p_tenant uuid, p_roles text[]) returns boolean
  language sql stable security definer set search_path = ''
as $$
  select exists (
    select 1 from public.membresias m
    where m.tenant_id = p_tenant
      and m.usuario_id = (select auth.uid())
      and m.rol = any (p_roles)
      and (m.rol <> 'alumno' or private.vence_vigente(p_tenant, m.usuario_id) is not null)
  )
$$;

create or replace function private.mis_inscripciones_activas() returns setof uuid
  language sql stable security definer set search_path = ''
as $$
  select i.id from public.inscripciones i
  where i.alumno_id = (select auth.uid()) and i.estado = 'activa' and private.tengo_acceso(i.tenant_id)
$$;

create or replace function private.inscrito_en(p_curso uuid) returns boolean
  language sql stable security definer set search_path = ''
as $$
  select exists (select 1 from public.inscripciones i
                 where i.curso_id = p_curso and i.alumno_id = (select auth.uid())
                   and i.estado = 'activa' and private.tengo_acceso(i.tenant_id))
$$;

-- Los certificados son del alumno aunque su acceso venza: los sigue viendo.
create function private.mis_inscripciones() returns setof uuid
  language sql stable security definer set search_path = ''
as $$
  select i.id from public.inscripciones i where i.alumno_id = (select auth.uid())
$$;
revoke all on function private.mis_inscripciones() from public;
grant execute on function private.mis_inscripciones() to authenticated;

drop policy certificados_select on public.certificados;
create policy certificados_select on public.certificados for select to authenticated
  using (inscripcion_id in (select private.mis_inscripciones())
         or private.tengo_rol(tenant_id, array['admin', 'docente']));

-- La unión libre ya no existe: nadie se da acceso a sí mismo.
drop function public.unirse_a_institucion(text, text);

-- ---------------------------------------------------------------------
-- Invitaciones de equipo: el admin da rol de docente/admin a un correo
-- que todavía no tiene cuenta. Al entrar con ese correo (verificado),
-- la invitación se convierte en su rol.
-- ---------------------------------------------------------------------
create table public.invitaciones_equipo (
  tenant_id  uuid not null references public.tenants (id) on delete cascade,
  email      text not null check (email = lower(email) and length(email) <= 254),
  rol        text not null check (rol in ('docente', 'admin')) references public.roles (codigo),
  creado_por text references public.perfiles (usuario_id) on delete set null,
  creado_en  timestamptz not null default now(),
  primary key (tenant_id, email, rol)
);
create index invitaciones_rol_idx on public.invitaciones_equipo (rol);
create index invitaciones_creador_idx on public.invitaciones_equipo (creado_por);
alter table public.invitaciones_equipo enable row level security;
create policy invitaciones_admin on public.invitaciones_equipo for select to authenticated
  using (private.tengo_rol(tenant_id, array['admin']));
grant select on public.invitaciones_equipo to authenticated;

-- ---------------------------------------------------------------------
-- Límite de intentos (anti-bots), con ventana que expira.
-- La clave se guarda como hash (no guardamos IPs ni correos en claro).
-- Devuelve false cuando ya se pasó del límite en la ventana.
-- ---------------------------------------------------------------------
create table private.intentos (
  clave          text primary key,          -- sha256 de "accion:ip" o "accion:correo"
  ventana_inicio timestamptz not null,
  cuenta         integer not null
);

create function public.permitir_intento(p_clave text, p_max integer, p_segundos integer) returns boolean
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_clave text;
  v_cuenta integer;
begin
  if p_clave is null or length(p_clave) > 400 or p_max not between 1 and 1000 or p_segundos not between 10 and 86400 then
    raise exception 'LIMITE_INVALIDO' using errcode = '22023';
  end if;
  v_clave := encode(sha256(convert_to(p_clave, 'UTF8')), 'hex');
  insert into private.intentos as i (clave, ventana_inicio, cuenta)
  values (v_clave, now(), 1)
  on conflict (clave) do update set
    cuenta = case when i.ventana_inicio < now() - make_interval(secs => p_segundos) then 1 else i.cuenta + 1 end,
    ventana_inicio = case when i.ventana_inicio < now() - make_interval(secs => p_segundos) then now() else i.ventana_inicio end
  returning cuenta into v_cuenta;
  -- Limpieza barata de vez en cuando (sin cron).
  if random() < 0.02 then
    delete from private.intentos where ventana_inicio < now() - interval '1 day';
  end if;
  return v_cuenta <= p_max;
end;
$$;
revoke all on function public.permitir_intento(text, integer, integer) from public;
grant execute on function public.permitir_intento(text, integer, integer) to anon, authenticated;

-- ---------------------------------------------------------------------
-- RPC: ¿este correo puede crear cuenta o recibir correos de Auth? La usa
-- la API ANTES de llamar a Auth: un correo que no es de la academia
-- nunca gasta un correo ni una llamada a Auth. Solo dice sí o no, y la
-- API responde lo mismo en los dos casos (no revela quién está).
-- Sí = alumno autorizado, invitación de equipo, o docente/admin actual.
-- ---------------------------------------------------------------------
create function public.correo_autorizado(p_slug text, p_email text) returns boolean
  language plpgsql stable security definer set search_path = ''
as $$
declare
  v_email  text := lower(btrim(coalesce(p_email, '')));
  v_tenant uuid;
begin
  select t.id into v_tenant from public.tenants t where t.slug = p_slug;
  if v_tenant is null then
    return false;
  end if;
  if exists (select 1 from public.alumnos_autorizados a
             where a.tenant_id = v_tenant and a.email = v_email and a.revocado_en is null)
     or exists (select 1 from public.invitaciones_equipo i where i.tenant_id = v_tenant and i.email = v_email) then
    return true;
  end if;
  begin
    return exists (select 1 from auth."user" u
                   join public.membresias m on m.usuario_id = u.id and m.tenant_id = v_tenant and m.rol <> 'alumno'
                   where lower(u.email) = v_email);
  exception when insufficient_privilege or undefined_table then
    return false;
  end;
end;
$$;
revoke all on function public.correo_autorizado(text, text) from public;
grant execute on function public.correo_autorizado(text, text) to anon, authenticated;

-- ---------------------------------------------------------------------
-- RPC: activar mi acceso (la API la llama en cada ingreso). Enlaza la
-- cuenta con su autorización la primera vez. Idempotente.
-- estado: 'activo' | 'no_autorizado' | 'revocado' | 'vencida'
-- ---------------------------------------------------------------------
create function public.activar_acceso(p_slug text, p_nombre text default null)
  returns table (estado text, vence date, motivo text)
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_uid    text := (select auth.uid());
  v_tenant uuid;
  v_correo record;
  v_aut    public.alumnos_autorizados%rowtype;
begin
  if v_uid is null then
    raise exception 'SIN_SESION' using errcode = '42501';
  end if;
  select t.id into v_tenant from public.tenants t where t.slug = p_slug;
  if not found then
    raise exception 'INSTITUCION_NO_EXISTE' using errcode = 'P0002';
  end if;

  -- Invitaciones de equipo para mi correo (verificado): pasan a ser roles.
  select * into v_correo from private.mi_correo();
  if v_correo.email is not null and coalesce(v_correo.verificado, false)
     and exists (select 1 from public.invitaciones_equipo i where i.tenant_id = v_tenant and i.email = v_correo.email) then
    insert into public.perfiles (usuario_id, nombre)
    values (v_uid, coalesce(nullif(btrim(p_nombre), ''), split_part(v_correo.email, '@', 1)))
    on conflict (usuario_id) do nothing;
    insert into public.membresias (tenant_id, usuario_id, rol)
    select v_tenant, v_uid, i.rol from public.invitaciones_equipo i where i.tenant_id = v_tenant and i.email = v_correo.email
    on conflict do nothing;
    delete from public.invitaciones_equipo i where i.tenant_id = v_tenant and i.email = v_correo.email;
  end if;

  -- Docente o admin: entra siempre.
  if exists (select 1 from public.membresias m
             where m.tenant_id = v_tenant and m.usuario_id = v_uid and m.rol <> 'alumno') then
    return query select 'activo'::text, null::date, null::text;
    return;
  end if;

  if v_correo.email is null or not coalesce(v_correo.verificado, false) then
    return query select 'no_autorizado'::text, null::date, null::text;
    return;
  end if;

  select * into v_aut from public.alumnos_autorizados a
  where a.tenant_id = v_tenant and a.email = v_correo.email
  for update;
  if not found then
    return query select 'no_autorizado'::text, null::date, null::text;
    return;
  end if;

  -- Primera vez (o cuenta nueva con el mismo correo verificado): enlazar.
  insert into public.perfiles (usuario_id, nombre)
  values (v_uid, coalesce(nullif(btrim(p_nombre), ''), v_aut.nombre))
  on conflict (usuario_id) do nothing;
  if v_aut.usuario_id is distinct from v_uid then
    update public.alumnos_autorizados a set usuario_id = v_uid where a.id = v_aut.id;
  end if;
  insert into public.membresias (tenant_id, usuario_id, rol) values (v_tenant, v_uid, 'alumno')
  on conflict do nothing;

  if v_aut.revocado_en is not null then
    return query select 'revocado'::text, null::date, v_aut.motivo_revocacion;
    return;
  end if;
  if private.vence_vigente(v_tenant, v_uid) is not null then
    return query select 'activo'::text, private.vence_vigente(v_tenant, v_uid), null::text;
  else
    return query select 'vencida'::text,
      (select max(s.vence) from public.suscripciones s where s.autorizado_id = v_aut.id and s.cancelada_en is null),
      null::text;
  end if;
end;
$$;
revoke all on function public.activar_acceso(text, text) from public;
grant execute on function public.activar_acceso(text, text) to authenticated;

-- ---------------------------------------------------------------------
-- Dar un periodo (al autorizar o al renovar) con su pago. Interna.
-- Si aún tiene días, el periodo nuevo empieza al terminar esos días.
-- ---------------------------------------------------------------------
create function private.dar_periodo(p_autorizado uuid, p_plan uuid, p_inicio date,
                                    p_monto_centimos integer, p_metodo text, p_referencia text)
  returns table (inicio date, vence date)
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_aut    public.alumnos_autorizados%rowtype;
  v_plan   public.planes%rowtype;
  v_ultimo date;
  v_inicio date;
  v_vence  date;
  v_id     uuid;
begin
  select * into v_aut from public.alumnos_autorizados a where a.id = p_autorizado;
  select * into v_plan from public.planes pl where pl.id = p_plan and pl.tenant_id = v_aut.tenant_id;
  if not found or not v_plan.activo then
    raise exception 'PLAN_INVALIDO' using errcode = 'P0001';
  end if;
  select max(s.vence) into v_ultimo from public.suscripciones s
  where s.autorizado_id = p_autorizado and s.cancelada_en is null and s.vence >= private.hoy();
  v_inicio := greatest(coalesce(p_inicio, private.hoy()), coalesce(v_ultimo + 1, private.hoy() - 3650));
  v_vence := v_inicio + v_plan.duracion_dias - 1;

  insert into public.suscripciones (tenant_id, autorizado_id, plan_id, inicio, vence, creada_por)
  values (v_aut.tenant_id, p_autorizado, p_plan, v_inicio, v_vence, (select auth.uid()))
  returning id into v_id;

  if p_metodo is not null then
    insert into public.pagos (tenant_id, suscripcion_id, monto_centimos, moneda, metodo, referencia, registrado_por)
    values (v_aut.tenant_id, v_id, coalesce(p_monto_centimos, v_plan.precio_centimos), v_plan.moneda, p_metodo,
            nullif(left(btrim(coalesce(p_referencia, '')), 120), ''), (select auth.uid()));
  end if;
  return query select v_inicio, v_vence;
end;
$$;
revoke all on function private.dar_periodo(uuid, uuid, date, integer, text, text) from public;

-- Para las funciones del dashboard: la autorización, si es de una
-- institución donde soy admin. Mismo error si no existe o es ajena.
create function private.autorizado_de_mi_institucion(p_autorizado uuid) returns public.alumnos_autorizados
  language plpgsql stable security definer set search_path = ''
as $$
declare v public.alumnos_autorizados%rowtype;
begin
  select * into v from public.alumnos_autorizados a where a.id = p_autorizado;
  if not found or not private.tengo_rol(v.tenant_id, array['admin']) then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  return v;
end;
$$;
revoke all on function private.autorizado_de_mi_institucion(uuid) from public;

-- ---------------------------------------------------------------------
-- RPC del dashboard (solo admin): autorizar un correo con su periodo.
-- Si el correo ya estaba (revocado o vencido), lo reactiva y le da un
-- periodo nuevo.
-- ---------------------------------------------------------------------
create function public.autorizar_alumno(p_tenant uuid, p_email text, p_nombre text, p_plan uuid,
                                        p_inicio date default null, p_monto_centimos integer default null,
                                        p_metodo text default null, p_referencia text default null)
  returns table (autorizado_id uuid, inicio date, vence date)
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_email text := private.correo_normalizado(p_email);
  v_id    uuid;
begin
  if not private.tengo_rol(p_tenant, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if length(btrim(coalesce(p_nombre, ''))) not between 2 and 120 then
    raise exception 'NOMBRE_INVALIDO' using errcode = '22023';
  end if;
  insert into public.alumnos_autorizados (tenant_id, email, nombre, creado_por)
  values (p_tenant, v_email, btrim(p_nombre), (select auth.uid()))
  on conflict (tenant_id, email) do update
    set nombre = excluded.nombre, revocado_en = null, motivo_revocacion = null
  returning id into v_id;
  return query select v_id, d.inicio, d.vence
    from private.dar_periodo(v_id, p_plan, p_inicio, p_monto_centimos, p_metodo, p_referencia) d;
end;
$$;
revoke all on function public.autorizar_alumno(uuid, text, text, uuid, date, integer, text, text) from public;
grant execute on function public.autorizar_alumno(uuid, text, text, uuid, date, integer, text, text) to authenticated;

create function public.renovar_acceso(p_autorizado uuid, p_plan uuid, p_inicio date default null,
                                      p_monto_centimos integer default null, p_metodo text default null,
                                      p_referencia text default null)
  returns table (inicio date, vence date)
  language plpgsql volatile security definer set search_path = ''
as $$
begin
  perform private.autorizado_de_mi_institucion(p_autorizado);
  return query select * from private.dar_periodo(p_autorizado, p_plan, p_inicio, p_monto_centimos, p_metodo, p_referencia);
end;
$$;
revoke all on function public.renovar_acceso(uuid, uuid, date, integer, text, text) from public;
grant execute on function public.renovar_acceso(uuid, uuid, date, integer, text, text) to authenticated;

create function public.revocar_acceso(p_autorizado uuid, p_motivo text default null) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
begin
  perform private.autorizado_de_mi_institucion(p_autorizado);
  update public.alumnos_autorizados a
  set revocado_en = now(), motivo_revocacion = nullif(left(btrim(coalesce(p_motivo, '')), 300), '')
  where a.id = p_autorizado;
end;
$$;
revoke all on function public.revocar_acceso(uuid, text) from public;
grant execute on function public.revocar_acceso(uuid, text) to authenticated;

create function public.restaurar_acceso(p_autorizado uuid) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
begin
  perform private.autorizado_de_mi_institucion(p_autorizado);
  update public.alumnos_autorizados a set revocado_en = null, motivo_revocacion = null where a.id = p_autorizado;
end;
$$;
revoke all on function public.restaurar_acceso(uuid) from public;
grant execute on function public.restaurar_acceso(uuid) to authenticated;

-- Corregir nombre o correo. El correo solo se cambia si la persona
-- todavía no creó su cuenta (después, su cuenta ya está enlazada).
create function public.editar_autorizado(p_autorizado uuid, p_nombre text, p_email text) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v     public.alumnos_autorizados%rowtype := private.autorizado_de_mi_institucion(p_autorizado);
  v_mail text := private.correo_normalizado(p_email);
begin
  if length(btrim(coalesce(p_nombre, ''))) not between 2 and 120 then
    raise exception 'NOMBRE_INVALIDO' using errcode = '22023';
  end if;
  if v_mail <> v.email and v.usuario_id is not null then
    raise exception 'CORREO_ENLAZADO' using errcode = 'P0001';
  end if;
  update public.alumnos_autorizados a set nombre = btrim(p_nombre), email = v_mail where a.id = p_autorizado;
end;
$$;
revoke all on function public.editar_autorizado(uuid, text, text) from public;
grant execute on function public.editar_autorizado(uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------
-- RPC del dashboard: lista de autorizados con su estado calculado.
-- 'por_vencer' = vence en 7 días o menos.
-- ---------------------------------------------------------------------
create function public.autorizados_de(p_tenant uuid)
  returns table (id uuid, email text, nombre text, cuenta_creada boolean, plan text, inicio date, vence date,
                 estado text, dias_restantes integer, motivo_revocacion text, creado_en timestamptz)
  language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.tengo_rol(p_tenant, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  return query
    with ultima as (
      select distinct on (s.autorizado_id) s.autorizado_id, s.inicio, s.vence, pl.nombre as plan
      from public.suscripciones s
      join public.planes pl on pl.id = s.plan_id
      where s.tenant_id = p_tenant and s.cancelada_en is null
      order by s.autorizado_id, s.vence desc
    ), vigente as (
      select s.autorizado_id from public.suscripciones s
      where s.tenant_id = p_tenant and s.cancelada_en is null and private.hoy() between s.inicio and s.vence
      group by s.autorizado_id
    )
    select a.id, a.email, a.nombre, a.usuario_id is not null, u.plan, u.inicio, u.vence,
           case when a.revocado_en is not null then 'revocado'
                when u.vence is null then 'sin_periodo'
                when v.autorizado_id is not null then
                  case when u.vence - private.hoy() <= 7 then 'por_vencer' else 'vigente' end
                when u.inicio > private.hoy() then 'programado'
                else 'vencido' end,
           case when u.vence is null then null else (u.vence - private.hoy())::integer end,
           a.motivo_revocacion, a.creado_en
    from public.alumnos_autorizados a
    left join ultima u on u.autorizado_id = a.id
    left join vigente v on v.autorizado_id = a.id
    where a.tenant_id = p_tenant
    order by (a.revocado_en is not null), u.vence nulls first, a.nombre
    limit 1000;
end;
$$;
revoke all on function public.autorizados_de(uuid) from public;
grant execute on function public.autorizados_de(uuid) to authenticated;

-- Historial de pagos (todo, o de un alumno).
create function public.pagos_de(p_tenant uuid, p_autorizado uuid default null)
  returns table (id uuid, autorizado_id uuid, email text, nombre text, plan text, monto_centimos integer,
                 moneda text, metodo text, referencia text, pagado_en timestamptz, inicio date, vence date,
                 registrado_por text)
  language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.tengo_rol(p_tenant, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  return query
    select p.id, a.id, a.email, a.nombre, pl.nombre, p.monto_centimos, p.moneda, p.metodo, p.referencia,
           p.pagado_en, s.inicio, s.vence, pf.nombre
    from public.pagos p
    join public.suscripciones s on s.id = p.suscripcion_id
    join public.alumnos_autorizados a on a.id = s.autorizado_id
    join public.planes pl on pl.id = s.plan_id
    left join public.perfiles pf on pf.usuario_id = p.registrado_por
    where p.tenant_id = p_tenant and (p_autorizado is null or a.id = p_autorizado)
    order by p.pagado_en desc
    limit 500;
end;
$$;
revoke all on function public.pagos_de(uuid, uuid) from public;
grant execute on function public.pagos_de(uuid, uuid) to authenticated;

-- ---------------------------------------------------------------------
-- Equipo: dar rol de docente o admin a alguien por su correo. Si ya
-- tiene cuenta, el rol es inmediato ('activo'); si no, queda invitado
-- ('invitado') y el rol llega cuando entre con ese correo verificado.
-- Quitar roles sigue con quitar_rol (migración 7).
-- ---------------------------------------------------------------------
create function public.dar_rol_por_correo(p_tenant uuid, p_email text, p_rol text) returns text
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_email text := private.correo_normalizado(p_email);
  v_uid   text;
  v_nom   text;
begin
  if not private.tengo_rol(p_tenant, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if p_rol not in ('docente', 'admin') then
    raise exception 'ROL_INVALIDO' using errcode = '22023';
  end if;
  select u.id, u.name into v_uid, v_nom from auth."user" u where lower(u.email) = v_email;
  if v_uid is null then
    insert into public.invitaciones_equipo (tenant_id, email, rol, creado_por)
    values (p_tenant, v_email, p_rol, (select auth.uid()))
    on conflict do nothing;
    return 'invitado';
  end if;
  insert into public.perfiles (usuario_id, nombre)
  values (v_uid, coalesce(nullif(btrim(v_nom), ''), split_part(v_email, '@', 1)))
  on conflict (usuario_id) do nothing;
  insert into public.membresias (tenant_id, usuario_id, rol) values (p_tenant, v_uid, p_rol)
  on conflict do nothing;
  return 'activo';
end;
$$;
revoke all on function public.dar_rol_por_correo(uuid, text, text) from public;
grant execute on function public.dar_rol_por_correo(uuid, text, text) to authenticated;

-- ---------------------------------------------------------------------
-- mi_contexto ahora dice hasta cuándo tengo acceso (para el aviso
-- "tu suscripción vence pronto"). Cambia la forma del resultado, por
-- eso se borra y se vuelve a crear.
-- ---------------------------------------------------------------------
drop function public.mi_contexto(text);
create function public.mi_contexto(p_slug text)
  returns table (tenant_id uuid, institucion text, nombre text, roles text[], acceso_vence date)
  language sql stable security invoker set search_path = ''
as $$
  select t.id, t.nombre, p.nombre,
         coalesce(array_agg(m.rol order by m.rol)
                  filter (where m.rol is not null
                          and (m.rol <> 'alumno' or private.vence_vigente(t.id, m.usuario_id) is not null)),
                  '{}'::text[]),
         private.vence_vigente(t.id, (select auth.uid()))
  from public.tenants t
  left join public.perfiles p on p.usuario_id = (select auth.uid())
  left join public.membresias m on m.tenant_id = t.id and m.usuario_id = (select auth.uid())
  where t.slug = p_slug
  group by t.id, t.nombre, p.nombre
$$;
revoke all on function public.mi_contexto(text) from public;
grant execute on function public.mi_contexto(text) to authenticated;
