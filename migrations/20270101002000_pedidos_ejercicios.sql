-- =====================================================================
-- Pedidos de ejercicios alternativos.
--
-- El LMS NO llama a ninguna IA. El docente deja un PEDIDO (sobre un
-- documento de práctica o sobre un ejercicio) con lo que pregunta el
-- método: grado, cantidad, reparto de dificultad, figuras y fuentes.
-- Luego el dueño, desde su propio Claude con el conector del LMS, toma
-- el pedido, lee el documento, guarda originales y variantes en
-- BORRADOR y lo marca listo. El docente revisa antes de publicar.
-- =====================================================================

create table public.pedidos_ejercicios (
  id           uuid primary key default gen_random_uuid(),
  tenant_id    uuid not null,
  curso_id     uuid not null,
  material_id  uuid references public.materiales (id) on delete cascade,
  ejercicio_id uuid references public.ejercicios (id) on delete cascade,
  creado_por   text not null default auth.uid() references public.perfiles (usuario_id),
  grado        text not null check (length(btrim(grado)) between 2 and 80),
  cantidad     integer not null check (cantidad between 1 and 50),
  pct_basico     integer not null check (pct_basico between 0 and 100),
  pct_intermedio integer not null check (pct_intermedio between 0 and 100),
  pct_avanzado   integer not null check (pct_avanzado between 0 and 100),
  con_figuras  boolean not null default false,
  fuentes      text not null default 'documento' check (fuentes in ('documento', 'buscar_mas')),
  notas        text not null default '' check (length(notas) <= 500),
  estado       text not null default 'pendiente'
                 check (estado in ('pendiente', 'en_proceso', 'listo', 'fallido', 'cancelado')),
  resultado    text check (length(resultado) <= 1000),
  -- Avance, para retomar tras un corte (p. ej. un límite de uso del plan).
  ejercicios_hechos integer not null default 0,
  ultimo_intento timestamptz,
  creado_en    timestamptz not null default now(),
  actualizado_en timestamptz not null default now(),
  check (num_nonnulls(material_id, ejercicio_id) = 1),
  check (pct_basico + pct_intermedio + pct_avanzado = 100),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade
);
create index pedidos_ejercicios_curso_idx on public.pedidos_ejercicios (tenant_id, curso_id, creado_en desc);
create index pedidos_ejercicios_material_idx on public.pedidos_ejercicios (material_id) where material_id is not null;
create index pedidos_ejercicios_ejercicio_idx on public.pedidos_ejercicios (ejercicio_id) where ejercicio_id is not null;
create index pedidos_ejercicios_creado_por_idx on public.pedidos_ejercicios (creado_por);
create index pedidos_ejercicios_pendientes_idx on public.pedidos_ejercicios (tenant_id, creado_en) where estado = 'pendiente';
create trigger pedidos_ejercicios_heredar before insert or update of curso_id on public.pedidos_ejercicios
  for each row execute function private.heredar_de_padre('cursos', 'curso_id');
create trigger pedidos_ejercicios_actualizado before update on public.pedidos_ejercicios
  for each row execute function private.tocar_actualizado();
alter table public.pedidos_ejercicios enable row level security;   -- sin grants: solo por funciones

create function private.pedido_json(p public.pedidos_ejercicios) returns jsonb
  language sql stable security definer set search_path = ''
as $$
  select jsonb_build_object(
    'id', p.id, 'curso_id', p.curso_id,
    'curso', (select c.titulo from public.cursos c where c.id = p.curso_id),
    'material_id', p.material_id,
    'material', (select m.titulo from public.materiales m where m.id = p.material_id),
    'ejercicio_id', p.ejercicio_id,
    'ejercicio', (select e.numero::text || coalesce(e.variante, '') from public.ejercicios e where e.id = p.ejercicio_id),
    'grado', p.grado, 'cantidad', p.cantidad,
    'reparto', jsonb_build_object('basico', p.pct_basico, 'intermedio', p.pct_intermedio, 'avanzado', p.pct_avanzado),
    'con_figuras', p.con_figuras, 'fuentes', p.fuentes, 'notas', p.notas,
    'estado', p.estado, 'resultado', p.resultado, 'ejercicios_hechos', p.ejercicios_hechos,
    'ultimo_intento', p.ultimo_intento, 'creado_en', p.creado_en, 'actualizado_en', p.actualizado_en)
$$;
revoke all on function private.pedido_json(public.pedidos_ejercicios) from public;

create function public.crear_pedido_ejercicios(
  p_curso uuid, p_material uuid, p_ejercicio uuid, p_grado text, p_cantidad integer,
  p_basico integer, p_intermedio integer, p_avanzado integer,
  p_con_figuras boolean default false, p_fuentes text default 'documento', p_notas text default '')
  returns uuid
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.gestiona_curso(p_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if p_material is not null and not exists (select 1 from public.materiales m where m.id = p_material and m.curso_id = p_curso) then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  if p_ejercicio is not null and not exists (select 1 from public.ejercicios e where e.id = p_ejercicio and e.curso_id = p_curso) then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  -- Un pedido abierto por documento o ejercicio: evita duplicados por doble clic.
  if exists (select 1 from public.pedidos_ejercicios
             where estado in ('pendiente', 'en_proceso')
               and (material_id = p_material or ejercicio_id = p_ejercicio)) then
    raise exception 'PEDIDO_ABIERTO' using errcode = 'P0001';
  end if;
  insert into public.pedidos_ejercicios (curso_id, material_id, ejercicio_id, grado, cantidad,
                                         pct_basico, pct_intermedio, pct_avanzado, con_figuras, fuentes, notas)
  values (p_curso, p_material, p_ejercicio, btrim(p_grado), p_cantidad, p_basico, p_intermedio, p_avanzado,
          coalesce(p_con_figuras, false), coalesce(p_fuentes, 'documento'), btrim(coalesce(p_notas, '')))
  returning id into v_id;
  return v_id;
end;
$$;

create function public.pedidos_ejercicios_del_curso(p_curso uuid) returns jsonb
  language plpgsql stable security definer set search_path = ''
as $$
begin
  if not private.gestiona_curso(p_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  return coalesce((select jsonb_agg(private.pedido_json(p) order by p.creado_en desc)
                   from public.pedidos_ejercicios p where p.curso_id = p_curso), '[]'::jsonb);
end;
$$;

-- Para el conector: lo pendiente de los cursos que gestionas en la academia.
create function public.pedidos_ejercicios_pendientes(p_tenant uuid) returns jsonb
  language sql stable security definer set search_path = ''
as $$
  select coalesce(jsonb_agg(private.pedido_json(p) order by p.creado_en), '[]'::jsonb)
  from public.pedidos_ejercicios p
  where p.tenant_id = p_tenant and p.estado in ('pendiente', 'en_proceso', 'fallido') and private.gestiona_curso(p.curso_id)
$$;

create function private.cambiar_pedido(p_pedido uuid, p_de text[], p_a text, p_resultado text) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v public.pedidos_ejercicios;
begin
  select * into v from public.pedidos_ejercicios where id = p_pedido for update;
  if v.id is null then
    raise exception 'PEDIDO_NO_EXISTE' using errcode = 'P0002';
  end if;
  if not private.gestiona_curso(v.curso_id) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if not (v.estado = any (p_de)) then
    raise exception 'PEDIDO_CERRADO' using errcode = 'P0001';
  end if;
  update public.pedidos_ejercicios
  set estado = p_a, resultado = coalesce(left(btrim(p_resultado), 1000), resultado),
      ultimo_intento = case when p_a in ('en_proceso', 'fallido', 'listo') then now() else ultimo_intento end
  where id = p_pedido;
end;
$$;
revoke all on function private.cambiar_pedido(uuid, text[], text, text) from public;

-- Tomar también retoma un pedido que falló (se sigue desde lo ya guardado).
create function public.tomar_pedido_ejercicios(p_pedido uuid) returns void
  language sql volatile security definer set search_path = ''
as $$ select private.cambiar_pedido(p_pedido, array['pendiente', 'en_proceso', 'fallido'], 'en_proceso', null) $$;

create function public.terminar_pedido_ejercicios(p_pedido uuid, p_resultado text) returns void
  language sql volatile security definer set search_path = ''
as $$ select private.cambiar_pedido(p_pedido, array['pendiente', 'en_proceso', 'fallido'], 'listo', p_resultado) $$;

-- Corte a medias (límite de uso, error): queda retomable, con lo hecho guardado.
create function public.fallar_pedido_ejercicios(p_pedido uuid, p_motivo text) returns void
  language sql volatile security definer set search_path = ''
as $$ select private.cambiar_pedido(p_pedido, array['en_proceso'], 'fallido', p_motivo) $$;

create function public.cancelar_pedido_ejercicios(p_pedido uuid) returns void
  language sql volatile security definer set search_path = ''
as $$ select private.cambiar_pedido(p_pedido, array['pendiente', 'en_proceso', 'fallido'], 'cancelado', null) $$;

-- ---------------------------------------------------------------------
-- Guardar cada ejercicio APENAS sale, con llave única (pedido, número):
-- si el conector reintenta, no se duplica; devuelve el que ya estaba.
--   * p_origen null  → un ORIGINAL detectado en el documento (fuente = el
--     título del documento), en borrador.
--   * p_origen <id>  → una VARIANTE de ese original, en borrador.
-- ---------------------------------------------------------------------
alter table public.ejercicios
  add column pedido_id uuid references public.pedidos_ejercicios (id) on delete set null,
  add column pedido_numero integer check (pedido_numero > 0),
  add constraint ejercicios_pedido_numero_unico unique (pedido_id, pedido_numero);
-- Si el pedido se borra, los ejercicios quedan (sin pedido): ya son del curso.

create function public.guardar_ejercicio_de_pedido(p_pedido uuid, p_numero integer, p_origen uuid,
                                                   p_enunciado text, p_nivel text, p_opciones jsonb,
                                                   p_clave text, p_solucion text)
  returns uuid
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v public.pedidos_ejercicios;
  v_id uuid;
begin
  select * into v from public.pedidos_ejercicios where id = p_pedido for update;
  if v.id is null then
    raise exception 'PEDIDO_NO_EXISTE' using errcode = 'P0002';
  end if;
  if not private.gestiona_curso(v.curso_id) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if v.estado not in ('pendiente', 'en_proceso', 'fallido') then
    raise exception 'PEDIDO_CERRADO' using errcode = 'P0001';
  end if;
  select id into v_id from public.ejercicios where pedido_id = p_pedido and pedido_numero = p_numero;
  if v_id is not null then
    return v_id;          -- reintento: ya estaba guardado
  end if;
  if p_origen is null then
    v_id := public.crear_ejercicio(v.curso_id, p_enunciado, p_nivel, p_opciones, p_clave, p_solucion,
                                   (select m.titulo from public.materiales m where m.id = v.material_id));
    update public.ejercicios set estado = 'borrador' where id = v_id;   -- el docente lo revisa
  else
    if not exists (select 1 from public.ejercicios e where e.id = p_origen and e.curso_id = v.curso_id) then
      raise exception 'NO_EXISTE' using errcode = 'P0002';
    end if;
    v_id := public.crear_variante(p_origen, p_enunciado, p_nivel, p_opciones, p_clave, p_solucion, 'ia');
  end if;
  update public.ejercicios set pedido_id = p_pedido, pedido_numero = p_numero where id = v_id;
  update public.pedidos_ejercicios
  set ejercicios_hechos = ejercicios_hechos + 1, ultimo_intento = now(),
      estado = case when estado = 'pendiente' then 'en_proceso' else estado end
  where id = p_pedido;
  return v_id;
end;
$$;
revoke all on function public.guardar_ejercicio_de_pedido(uuid, integer, uuid, text, text, jsonb, text, text) from public;
grant execute on function public.guardar_ejercicio_de_pedido(uuid, integer, uuid, text, text, jsonb, text, text) to authenticated;
revoke all on function public.fallar_pedido_ejercicios(uuid, text) from public;
grant execute on function public.fallar_pedido_ejercicios(uuid, text) to authenticated;

revoke all on function public.crear_pedido_ejercicios(uuid, uuid, uuid, text, integer, integer, integer, integer, boolean, text, text) from public;
revoke all on function public.pedidos_ejercicios_del_curso(uuid) from public;
revoke all on function public.pedidos_ejercicios_pendientes(uuid) from public;
revoke all on function public.tomar_pedido_ejercicios(uuid) from public;
revoke all on function public.terminar_pedido_ejercicios(uuid, text) from public;
revoke all on function public.cancelar_pedido_ejercicios(uuid) from public;
grant execute on function public.crear_pedido_ejercicios(uuid, uuid, uuid, text, integer, integer, integer, integer, boolean, text, text) to authenticated;
grant execute on function public.pedidos_ejercicios_del_curso(uuid) to authenticated;
grant execute on function public.pedidos_ejercicios_pendientes(uuid) to authenticated;
grant execute on function public.tomar_pedido_ejercicios(uuid) to authenticated;
grant execute on function public.terminar_pedido_ejercicios(uuid, text) to authenticated;
grant execute on function public.cancelar_pedido_ejercicios(uuid) to authenticated;
