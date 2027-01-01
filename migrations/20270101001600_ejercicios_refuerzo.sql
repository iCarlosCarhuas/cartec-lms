-- =====================================================================
-- Práctica y Refuerzo: ejercicios originales y sus variantes.
--
-- * Un ejercicio ORIGINAL tiene número (12) y, si vino de otro lado, su
--   fuente. Una VARIANTE guarda a su original (origen_id) y una letra
--   (12a, 12b): así el alumno las ve en "Refuerzo" ligadas solo por la
--   numeración, y el docente las ve plegadas bajo su original.
-- * Alternativas A–E en su propia tabla; la clave y la solución en
--   tablas aparte que el alumno no puede leer (como respuestas_correctas).
--   El alumno solo recibe la clave al responder (revisar_ejercicio).
-- * Las variantes nacen en BORRADOR (a mano o generadas con IA) y el
--   alumno no las ve hasta que el docente las publica.
-- * Cualquier ejercicio se puede copiar a una evaluación (simulacro).
-- * La generación con IA tiene un cupo mensual por academia; sin cupo
--   (0, lo de fábrica) la API ni siquiera llama al proveedor.
--
-- Todo el acceso es por funciones: las tablas no tienen grants para
-- authenticated, así no hay forma de leer claves con el Data API.
-- =====================================================================

create table public.ejercicios (
  id           uuid primary key default gen_random_uuid(),
  tenant_id    uuid not null,
  curso_id     uuid not null,
  numero       smallint not null check (numero between 1 and 999),
  -- Variante: su original y su letra. Original: los dos nulos.
  origen_id    uuid,
  variante     char(1) check (variante between 'a' and 'z'),
  enunciado    text not null check (length(enunciado) between 3 and 4000),
  nivel        text not null check (nivel in ('basico', 'intermedio', 'avanzado')),
  estado       text not null default 'borrador' check (estado in ('borrador', 'publicado')),
  -- Solo del original: de dónde salió (práctica, libro, enlace).
  fuente       text check (length(fuente) <= 500),
  generado_por text not null default 'docente' check (generado_por in ('docente', 'ia')),
  creado_por   text not null default auth.uid(),
  creado_en    timestamptz not null default now(),
  unique (tenant_id, id),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade,
  foreign key (origen_id) references public.ejercicios (id) on delete cascade,
  check ((origen_id is null) = (variante is null)),
  check (origen_id is null or fuente is null)
);
-- Un número por original en el curso; una letra por variante del original.
create unique index ejercicios_numero_original on public.ejercicios (curso_id, numero) where origen_id is null;
create unique index ejercicios_letra_variante on public.ejercicios (origen_id, variante) where origen_id is not null;
create index ejercicios_tenant_idx on public.ejercicios (tenant_id, curso_id);
create index ejercicios_origen_idx on public.ejercicios (origen_id);

create table public.ejercicio_opciones (
  ejercicio_id uuid not null references public.ejercicios (id) on delete cascade,
  letra        char(1) not null check (letra between 'A' and 'E'),
  texto        text not null check (length(texto) between 1 and 1000),
  primary key (ejercicio_id, letra)
);

-- Lo que el alumno no ve hasta responder.
create table public.ejercicio_claves (
  ejercicio_id uuid primary key references public.ejercicios (id) on delete cascade,
  letra        char(1) not null check (letra between 'A' and 'E'),
  solucion     text not null check (length(solucion) between 3 and 8000),
  foreign key (ejercicio_id, letra) references public.ejercicio_opciones (ejercicio_id, letra)
);

create index ejercicio_claves_opcion_idx on public.ejercicio_claves (ejercicio_id, letra);

alter table public.ejercicios enable row level security;
alter table public.ejercicio_opciones enable row level security;
alter table public.ejercicio_claves enable row level security;
-- Sin políticas ni grants para authenticated: solo por las funciones de abajo.

-- Cupo de generación con IA (cuántas variantes al mes por academia).
create table private.cupo_ia (
  tenant_id    uuid primary key references public.tenants (id) on delete cascade,
  por_mes      integer not null default 0 check (por_mes between 0 and 10000)
);
create table private.uso_ia (
  tenant_id    uuid not null references public.tenants (id) on delete cascade,
  mes          date not null,
  usadas       integer not null default 0,
  primary key (tenant_id, mes)
);

create trigger ejercicios_heredar before insert or update of curso_id on public.ejercicios
  for each row execute function private.heredar_de_padre('cursos', 'curso_id');

-- ---------------------------------------------------------------------
-- Ayudas
-- ---------------------------------------------------------------------
create function private.curso_de_ejercicio(p_ejercicio uuid) returns uuid
  language sql stable security definer set search_path = ''
as $$ select curso_id from public.ejercicios where id = p_ejercicio $$;
revoke all on function private.curso_de_ejercicio(uuid) from public;

-- Valida y guarda las 5 alternativas y la clave.
create function private.guardar_opciones(p_ejercicio uuid, p_opciones jsonb, p_clave text, p_solucion text)
  returns void
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_letras text[];
begin
  if jsonb_typeof(p_opciones) <> 'array' then
    raise exception 'VALIDACION: las alternativas van en una lista' using errcode = '22023';
  end if;
  select array_agg(upper(o ->> 'letra') order by upper(o ->> 'letra')) into v_letras
  from jsonb_array_elements(p_opciones) o;
  if v_letras is distinct from array['A', 'B', 'C', 'D', 'E'] then
    raise exception 'VALIDACION: van cinco alternativas, de la A a la E' using errcode = '22023';
  end if;
  if upper(p_clave) not in ('A', 'B', 'C', 'D', 'E') then
    raise exception 'VALIDACION: la clave es una letra de la A a la E' using errcode = '22023';
  end if;
  insert into public.ejercicio_opciones (ejercicio_id, letra, texto)
  select p_ejercicio, upper(o ->> 'letra'), trim(o ->> 'texto') from jsonb_array_elements(p_opciones) o;
  insert into public.ejercicio_claves (ejercicio_id, letra, solucion) values (p_ejercicio, upper(p_clave), trim(p_solucion));
end;
$$;
revoke all on function private.guardar_opciones(uuid, jsonb, text, text) from public;

-- ---------------------------------------------------------------------
-- Docente (o admin) del curso
-- ---------------------------------------------------------------------
create function public.crear_ejercicio(p_curso uuid, p_enunciado text, p_nivel text, p_opciones jsonb, p_clave text,
                                       p_solucion text, p_fuente text default null, p_numero integer default null)
  returns uuid
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_id uuid;
  v_numero integer := p_numero;
begin
  if not private.gestiona_curso(p_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('ejercicios:' || p_curso::text, 0));
  if v_numero is null then
    select coalesce(max(numero), 0) + 1 into v_numero from public.ejercicios where curso_id = p_curso and origen_id is null;
  end if;
  insert into public.ejercicios (curso_id, numero, enunciado, nivel, fuente, estado)
  values (p_curso, v_numero, trim(p_enunciado), p_nivel, nullif(trim(p_fuente), ''), 'publicado')
  returning id into v_id;
  perform private.guardar_opciones(v_id, p_opciones, p_clave, p_solucion);
  return v_id;
end;
$$;

create function public.crear_variante(p_origen uuid, p_enunciado text, p_nivel text, p_opciones jsonb, p_clave text,
                                      p_solucion text, p_generado_por text default 'docente')
  returns uuid
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_o public.ejercicios;
  v_letra char(1);
  v_id uuid;
begin
  select * into v_o from public.ejercicios where id = p_origen;
  if v_o.id is null or v_o.origen_id is not null then
    raise exception 'NO_EXISTE' using errcode = 'P0002';  -- solo se varía un original
  end if;
  if not private.gestiona_curso(v_o.curso_id) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  perform pg_advisory_xact_lock(hashtextextended('variantes:' || p_origen::text, 0));
  select chr(ascii('a') + count(*)::integer) into v_letra from public.ejercicios where origen_id = p_origen;
  if v_letra > 'z' then
    raise exception 'VALIDACION: un ejercicio admite hasta 26 variantes' using errcode = '22023';
  end if;
  insert into public.ejercicios (curso_id, numero, origen_id, variante, enunciado, nivel, estado, generado_por)
  values (v_o.curso_id, v_o.numero, p_origen, v_letra, trim(p_enunciado), p_nivel, 'borrador', p_generado_por)
  returning id into v_id;
  perform private.guardar_opciones(v_id, p_opciones, p_clave, p_solucion);
  return v_id;
end;
$$;

create function public.publicar_ejercicio(p_ejercicio uuid, p_publicar boolean default true) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
begin
  if not private.gestiona_curso(private.curso_de_ejercicio(p_ejercicio)) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  update public.ejercicios set estado = case when p_publicar then 'publicado' else 'borrador' end where id = p_ejercicio;
end;
$$;

create function public.borrar_ejercicio(p_ejercicio uuid) returns void
  language plpgsql volatile security definer set search_path = ''
as $$
begin
  if not private.gestiona_curso(private.curso_de_ejercicio(p_ejercicio)) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  delete from public.ejercicios where id = p_ejercicio;  -- sus variantes se van con él
end;
$$;

-- Copia un ejercicio (original o variante) como pregunta de una
-- evaluación del mismo curso: así sirve en simulacros y da nota.
create function public.agregar_ejercicio_a_evaluacion(p_ejercicio uuid, p_evaluacion uuid) returns uuid
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_e public.ejercicios;
  v_pregunta uuid;
  v_orden integer;
begin
  select * into v_e from public.ejercicios where id = p_ejercicio;
  if v_e.id is null or not private.gestiona_curso(v_e.curso_id)
     or v_e.curso_id is distinct from private.curso_de_evaluacion(p_evaluacion) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  select coalesce(max(orden), 0) + 1 into v_orden from public.preguntas where evaluacion_id = p_evaluacion;
  insert into public.preguntas (evaluacion_id, enunciado, orden) values (p_evaluacion, v_e.enunciado, v_orden)
  returning id into v_pregunta;
  insert into public.opciones (pregunta_id, texto, orden)
  select v_pregunta, o.texto, ascii(o.letra) - ascii('A') + 1 from public.ejercicio_opciones o where o.ejercicio_id = p_ejercicio;
  insert into public.respuestas_correctas (pregunta_id, opcion_id)
  select v_pregunta, op.id from public.opciones op
  join public.ejercicio_claves k on k.ejercicio_id = p_ejercicio
  where op.pregunta_id = v_pregunta and op.orden = ascii(k.letra) - ascii('A') + 1;
  return v_pregunta;
end;
$$;

-- ---------------------------------------------------------------------
-- Lista para la pantalla. El docente ve todo (borradores, clave,
-- solución, fuente); el alumno inscrito, solo lo publicado y sin clave.
-- Orden: cada original y debajo sus variantes (12, 12a, 12b, 13...).
-- ---------------------------------------------------------------------
create function public.ejercicios_del_curso(p_curso uuid) returns jsonb
  language plpgsql stable security definer set search_path = ''
as $$
declare
  v_gestiona boolean := private.gestiona_curso(p_curso);
begin
  if not v_gestiona and not private.inscrito_en(p_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  return coalesce((
    select jsonb_agg(jsonb_strip_nulls(jsonb_build_object(
             'id', e.id, 'numero', e.numero, 'variante', e.variante, 'origen_id', e.origen_id,
             'enunciado', e.enunciado, 'nivel', e.nivel, 'estado', e.estado,
             'opciones', (select jsonb_agg(jsonb_build_object('letra', o.letra, 'texto', o.texto) order by o.letra)
                          from public.ejercicio_opciones o where o.ejercicio_id = e.id),
             'fuente', case when v_gestiona then e.fuente end,
             'generado_por', case when v_gestiona then e.generado_por end,
             'clave', case when v_gestiona then k.letra end,
             'solucion', case when v_gestiona then k.solucion end))
           order by e.numero, e.variante nulls first)
    from public.ejercicios e
    left join public.ejercicio_claves k on k.ejercicio_id = e.id
    where e.curso_id = p_curso
      and (v_gestiona or (e.estado = 'publicado'
                          -- una variante publicada de un original en borrador no se muestra
                          and (e.origen_id is null or exists (select 1 from public.ejercicios o
                                                              where o.id = e.origen_id and o.estado = 'publicado'))))
  ), '[]'::jsonb);
end;
$$;

-- El alumno responde: recién ahí recibe si acertó, la clave y la solución.
create function public.revisar_ejercicio(p_ejercicio uuid, p_letra text) returns jsonb
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_curso uuid := private.curso_de_ejercicio(p_ejercicio);
  v_estado text;
  v_k public.ejercicio_claves;
begin
  select estado into v_estado from public.ejercicios where id = p_ejercicio;
  if v_curso is null or not (private.gestiona_curso(v_curso) or (private.inscrito_en(v_curso) and v_estado = 'publicado')) then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  select * into v_k from public.ejercicio_claves where ejercicio_id = p_ejercicio;
  return jsonb_build_object('correcta', upper(p_letra) = v_k.letra, 'clave', v_k.letra, 'solucion', v_k.solucion);
end;
$$;

-- La API lo llama ANTES de pedir variantes a un proveedor de IA.
create function public.reservar_generacion_ia(p_origen uuid, p_cantidad integer) returns integer
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_tenant uuid;
  v_curso uuid;
  v_cupo integer;
  v_usadas integer;
  v_mes date := date_trunc('month', now())::date;
begin
  select tenant_id, curso_id into v_tenant, v_curso from public.ejercicios where id = p_origen and origen_id is null;
  if v_curso is null or not private.gestiona_curso(v_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if p_cantidad not between 1 and 5 then
    raise exception 'VALIDACION: se generan de 1 a 5 variantes por vez' using errcode = '22023';
  end if;
  select coalesce((select por_mes from private.cupo_ia where tenant_id = v_tenant), 0) into v_cupo;
  if v_cupo = 0 then
    raise exception 'IA_NO_ACTIVADA' using errcode = 'P0001';
  end if;
  insert into private.uso_ia (tenant_id, mes, usadas) values (v_tenant, v_mes, 0) on conflict do nothing;
  update private.uso_ia set usadas = usadas + p_cantidad
  where tenant_id = v_tenant and mes = v_mes and usadas + p_cantidad <= v_cupo
  returning usadas into v_usadas;
  if v_usadas is null then
    raise exception 'CUPO_IA' using errcode = 'P0001';
  end if;
  return v_cupo - v_usadas;  -- lo que queda este mes
end;
$$;

do $$
declare f text;
begin
  foreach f in array array[
    'public.crear_ejercicio(uuid, text, text, jsonb, text, text, text, integer)',
    'public.crear_variante(uuid, text, text, jsonb, text, text, text)',
    'public.publicar_ejercicio(uuid, boolean)',
    'public.borrar_ejercicio(uuid)',
    'public.agregar_ejercicio_a_evaluacion(uuid, uuid)',
    'public.ejercicios_del_curso(uuid)',
    'public.revisar_ejercicio(uuid, text)',
    'public.reservar_generacion_ia(uuid, integer)'] loop
    execute format('revoke all on function %s from public', f);
    execute format('grant execute on function %s to authenticated', f);
  end loop;
end $$;
