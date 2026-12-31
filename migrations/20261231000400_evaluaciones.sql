-- =====================================================================
-- Migración 4: evaluaciones, intentos y certificados
-- ---------------------------------------------------------------------
-- Decisiones:
--   * "Evaluación final" no es una columna: es la evaluación del curso
--     con modulo_id NULL (un dato derivable no se guarda dos veces).
--   * Las respuestas correctas viven en su propia tabla con RLS: el
--     alumno puede leer preguntas y opciones, pero NUNCA las claves.
--   * El alumno no puede insertar intentos ni certificados. Solo la
--     función enviar_intento (security definer) califica y emite, en una
--     transacción atómica y con bloqueo para evitar carreras.
-- =====================================================================

create table public.evaluaciones (
  id              uuid primary key default gen_random_uuid(),
  tenant_id       uuid not null,
  curso_id        uuid not null,
  modulo_id       uuid,                                   -- NULL = evaluación final
  titulo          text not null check (length(titulo) between 3 and 160),
  nota_aprobacion numeric(5,2) not null default 60 check (nota_aprobacion between 0 and 100),
  max_intentos    smallint not null default 3 check (max_intentos between 1 and 20),
  creado_en       timestamptz not null default now(),
  unique (tenant_id, id),
  unique (curso_id, id),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id) on delete cascade,
  foreign key (curso_id, modulo_id) references public.modulos (curso_id, id) on delete cascade
);
-- Una sola evaluación final por curso (índice único PARCIAL).
create unique index evaluaciones_final_unica on public.evaluaciones (curso_id) where modulo_id is null;
create index evaluaciones_modulo_idx on public.evaluaciones (curso_id, modulo_id);
create index evaluaciones_tenant_curso_idx on public.evaluaciones (tenant_id, curso_id);
create trigger evaluaciones_heredar before insert or update of curso_id on public.evaluaciones
  for each row execute function private.heredar_de_padre('cursos', 'curso_id');

create table public.preguntas (
  id            uuid primary key default gen_random_uuid(),
  tenant_id     uuid not null,
  evaluacion_id uuid not null,
  enunciado     text not null check (length(enunciado) between 3 and 4000),
  puntaje       numeric(6,2) not null default 1 check (puntaje > 0),
  orden         smallint not null check (orden > 0),
  unique (evaluacion_id, orden) deferrable initially immediate,
  unique (evaluacion_id, id),
  unique (tenant_id, id),
  foreign key (tenant_id, evaluacion_id) references public.evaluaciones (tenant_id, id) on delete cascade
);
create index preguntas_tenant_idx on public.preguntas (tenant_id, evaluacion_id);
create trigger preguntas_heredar before insert or update of evaluacion_id on public.preguntas
  for each row execute function private.heredar_de_padre('evaluaciones', 'evaluacion_id');

create table public.opciones (
  id          uuid primary key default gen_random_uuid(),
  tenant_id   uuid not null,
  pregunta_id uuid not null,
  texto       text not null check (length(texto) between 1 and 1000),
  orden       smallint not null check (orden > 0),
  unique (pregunta_id, orden) deferrable initially immediate,
  unique (pregunta_id, id),
  foreign key (tenant_id, pregunta_id) references public.preguntas (tenant_id, id) on delete cascade
);
create index opciones_tenant_idx on public.opciones (tenant_id, pregunta_id);
create trigger opciones_heredar before insert or update of pregunta_id on public.opciones
  for each row execute function private.heredar_de_padre('preguntas', 'pregunta_id');

create table public.respuestas_correctas (
  tenant_id   uuid not null references public.tenants (id) on delete cascade,
  pregunta_id uuid not null,
  opcion_id   uuid not null,
  primary key (pregunta_id, opcion_id),
  foreign key (pregunta_id, opcion_id) references public.opciones (pregunta_id, id) on delete cascade
);
create index respuestas_correctas_tenant_idx on public.respuestas_correctas (tenant_id);
create trigger claves_heredar before insert or update of pregunta_id on public.respuestas_correctas
  for each row execute function private.heredar_de_padre('preguntas', 'pregunta_id');

create table public.intentos (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null,
  curso_id       uuid not null,
  inscripcion_id uuid not null,
  evaluacion_id  uuid not null,
  numero         smallint not null check (numero > 0),
  nota           numeric(5,2) not null check (nota between 0 and 100),
  aprobado       boolean not null,
  enviado_en     timestamptz not null default now(),
  unique (inscripcion_id, evaluacion_id, numero),
  unique (id, evaluacion_id),
  foreign key (tenant_id, curso_id) references public.cursos (tenant_id, id),
  -- El intento es de una inscripción y de una evaluación del MISMO curso.
  foreign key (curso_id, inscripcion_id) references public.inscripciones (curso_id, id),
  foreign key (curso_id, evaluacion_id) references public.evaluaciones (curso_id, id)
);
create index intentos_evaluacion_idx on public.intentos (curso_id, evaluacion_id);
create index intentos_tenant_idx on public.intentos (tenant_id, enviado_en);
create index intentos_tenant_curso_idx on public.intentos (tenant_id, curso_id);
create index intentos_inscripcion_idx on public.intentos (curso_id, inscripcion_id);

create table public.respuestas (
  tenant_id     uuid not null,
  intento_id    uuid not null,
  evaluacion_id uuid not null,
  pregunta_id   uuid not null,
  opcion_id     uuid not null,
  primary key (intento_id, pregunta_id, opcion_id),
  foreign key (intento_id, evaluacion_id) references public.intentos (id, evaluacion_id) on delete cascade,
  foreign key (evaluacion_id, pregunta_id) references public.preguntas (evaluacion_id, id),
  foreign key (pregunta_id, opcion_id) references public.opciones (pregunta_id, id)
);
create index respuestas_pregunta_idx on public.respuestas (evaluacion_id, pregunta_id);
create index respuestas_opcion_idx on public.respuestas (pregunta_id, opcion_id);
create index respuestas_tenant_idx on public.respuestas (tenant_id);
create index respuestas_intento_idx on public.respuestas (intento_id, evaluacion_id);

create table public.certificados (
  id             uuid primary key default gen_random_uuid(),
  tenant_id      uuid not null references public.tenants (id),
  inscripcion_id uuid not null unique references public.inscripciones (id),
  intento_id     uuid not null references public.intentos (id),   -- la evidencia
  codigo         text not null unique check (codigo ~ '^[A-F0-9]{4}(-[A-F0-9]{4}){3}$'),
  emitido_en     timestamptz not null default now()
);
create index certificados_tenant_idx on public.certificados (tenant_id, emitido_en);
create index certificados_intento_idx on public.certificados (intento_id);

-- ---------------------------------------------------------------------
-- Auxiliares
-- ---------------------------------------------------------------------
create function private.curso_de_evaluacion(p_evaluacion uuid) returns uuid
  language sql stable security definer set search_path = ''
as $$ select e.curso_id from public.evaluaciones e where e.id = p_evaluacion $$;

create function private.curso_de_pregunta(p_pregunta uuid) returns uuid
  language sql stable security definer set search_path = ''
as $$
  select e.curso_id from public.preguntas p
  join public.evaluaciones e on e.id = p.evaluacion_id
  where p.id = p_pregunta
$$;

-- 16 caracteres hexadecimales al azar en 4 grupos: ABCD-1234-...
create function private.nuevo_codigo_certificado() returns text
  language sql volatile set search_path = ''
as $$
  select upper(regexp_replace(substr(replace(gen_random_uuid()::text, '-', ''), 1, 16),
                              '(.{4})(.{4})(.{4})(.{4})', '\1-\2-\3-\4'))
$$;

-- Convierte el JSON de respuestas en filas (pregunta, opción), sin duplicados.
create function private.seleccion(p_respuestas jsonb)
  returns table (pregunta_id uuid, opcion_id uuid)
  language sql immutable set search_path = ''
as $$
  select distinct (e ->> 'pregunta_id')::uuid, o::uuid
  from jsonb_array_elements(p_respuestas) e
  cross join lateral jsonb_array_elements_text(coalesce(e -> 'opciones', '[]'::jsonb)) o
$$;
revoke all on function private.seleccion(jsonb) from public;

revoke all on function private.curso_de_evaluacion(uuid) from public;
revoke all on function private.curso_de_pregunta(uuid) from public;
revoke all on function private.nuevo_codigo_certificado() from public;
grant execute on function private.curso_de_evaluacion(uuid) to authenticated;
grant execute on function private.curso_de_pregunta(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- RLS
-- ---------------------------------------------------------------------
alter table public.evaluaciones enable row level security;
create policy evaluaciones_select on public.evaluaciones for select to authenticated
  using (private.inscrito_en(curso_id) or private.gestiona_curso(curso_id));
create policy evaluaciones_insert on public.evaluaciones for insert to authenticated
  with check (private.gestiona_curso(curso_id));
create policy evaluaciones_update on public.evaluaciones for update to authenticated
  using (private.gestiona_curso(curso_id)) with check (private.gestiona_curso(curso_id));
create policy evaluaciones_delete on public.evaluaciones for delete to authenticated
  using (private.gestiona_curso(curso_id));
grant select on public.evaluaciones to authenticated;
grant insert (curso_id, modulo_id, titulo, nota_aprobacion, max_intentos),
      update (modulo_id, titulo, nota_aprobacion, max_intentos),
      delete
  on public.evaluaciones to authenticated;

alter table public.preguntas enable row level security;
create policy preguntas_select on public.preguntas for select to authenticated
  using (private.inscrito_en(private.curso_de_evaluacion(evaluacion_id))
         or private.gestiona_curso(private.curso_de_evaluacion(evaluacion_id)));
create policy preguntas_escritura on public.preguntas for all to authenticated
  using (private.gestiona_curso(private.curso_de_evaluacion(evaluacion_id)))
  with check (private.gestiona_curso(private.curso_de_evaluacion(evaluacion_id)));
grant select on public.preguntas to authenticated;
grant insert (evaluacion_id, enunciado, puntaje, orden),
      update (enunciado, puntaje, orden),
      delete
  on public.preguntas to authenticated;

alter table public.opciones enable row level security;
create policy opciones_select on public.opciones for select to authenticated
  using (private.inscrito_en(private.curso_de_pregunta(pregunta_id))
         or private.gestiona_curso(private.curso_de_pregunta(pregunta_id)));
create policy opciones_escritura on public.opciones for all to authenticated
  using (private.gestiona_curso(private.curso_de_pregunta(pregunta_id)))
  with check (private.gestiona_curso(private.curso_de_pregunta(pregunta_id)));
grant select on public.opciones to authenticated;
grant insert (pregunta_id, texto, orden), update (texto, orden), delete on public.opciones to authenticated;

-- Claves: SOLO quien gestiona el curso. El alumno ve 0 filas.
alter table public.respuestas_correctas enable row level security;
create policy claves_gestion on public.respuestas_correctas for all to authenticated
  using (private.gestiona_curso(private.curso_de_pregunta(pregunta_id)))
  with check (private.gestiona_curso(private.curso_de_pregunta(pregunta_id)));
grant select, delete on public.respuestas_correctas to authenticated;
grant insert (pregunta_id, opcion_id) on public.respuestas_correctas to authenticated;

-- Intentos, respuestas y certificados: solo lectura para alumnos y
-- docentes. Nadie (salvo enviar_intento) puede escribir.
alter table public.intentos enable row level security;
create policy intentos_select on public.intentos for select to authenticated
  using (inscripcion_id in (select private.mis_inscripciones_activas())
         or private.gestiona_curso(curso_id));
grant select on public.intentos to authenticated;

alter table public.respuestas enable row level security;
create policy respuestas_select on public.respuestas for select to authenticated
  using (exists (select 1 from public.intentos i where i.id = intento_id));  -- hereda la RLS de intentos
grant select on public.respuestas to authenticated;

alter table public.certificados enable row level security;
create policy certificados_select on public.certificados for select to authenticated
  using (inscripcion_id in (select private.mis_inscripciones_activas())
         or private.tengo_rol(tenant_id, array['admin', 'docente']));
grant select on public.certificados to authenticated;

-- ---------------------------------------------------------------------
-- RPC: enviar y calificar un intento.
-- p_respuestas = [{"pregunta_id": "...", "opciones": ["...", "..."]}, ...]
-- Regla de calificación: una pregunta vale su puntaje completo solo si
-- el conjunto marcado es EXACTAMENTE el conjunto correcto.
-- Nota = 100 * puntos obtenidos / puntos totales (0 a 100).
-- ---------------------------------------------------------------------
create function public.enviar_intento(p_evaluacion uuid, p_respuestas jsonb)
  returns table (intento_id uuid, numero smallint, nota numeric, aprobado boolean,
                 nota_aprobacion numeric, intentos_restantes integer, certificado_codigo text)
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_uid       text := (select auth.uid());
  v_ev        public.evaluaciones%rowtype;
  v_insc      uuid;
  v_previos   integer;
  v_total     numeric;
  v_obtenido  numeric;
  v_nota      numeric(5,2);
  v_aprobado  boolean;
  v_intento   uuid;
  v_codigo    text;
begin
  if v_uid is null then
    raise exception 'SIN_SESION' using errcode = '42501';
  end if;
  if jsonb_typeof(p_respuestas) is distinct from 'array'
     or jsonb_array_length(p_respuestas) = 0
     or jsonb_array_length(p_respuestas) > 500 then
    raise exception 'RESPUESTA_INVALIDA' using errcode = '22023';
  end if;

  select * into v_ev from public.evaluaciones e where e.id = p_evaluacion;
  if not found then
    raise exception 'EVALUACION_NO_EXISTE' using errcode = 'P0002';
  end if;

  -- FOR UPDATE bloquea la inscripción: dos envíos simultáneos del mismo
  -- alumno se ejecutan uno tras otro (no se salta el límite de intentos).
  select i.id into v_insc
  from public.inscripciones i
  join public.cursos c on c.id = i.curso_id and c.estado = 'publicado'
  where i.curso_id = v_ev.curso_id and i.alumno_id = v_uid and i.estado = 'activa'
  for update of i;
  if v_insc is null then
    raise exception 'NO_INSCRITO' using errcode = 'P0001';
  end if;

  if exists (select 1 from public.intentos t
             where t.inscripcion_id = v_insc and t.evaluacion_id = p_evaluacion and t.aprobado) then
    raise exception 'YA_APROBADA' using errcode = 'P0001';
  end if;

  select count(*) into v_previos from public.intentos t
  where t.inscripcion_id = v_insc and t.evaluacion_id = p_evaluacion;
  if v_previos >= v_ev.max_intentos then
    raise exception 'SIN_INTENTOS' using errcode = 'P0001';
  end if;

  -- Toda opción marcada debe ser de una pregunta de ESTA evaluación.
  if exists (
    select 1 from private.seleccion(p_respuestas) s
    where not exists (select 1 from public.opciones o
                      join public.preguntas p on p.id = o.pregunta_id
                      where o.id = s.opcion_id and o.pregunta_id = s.pregunta_id
                        and p.evaluacion_id = p_evaluacion)
  ) then
    raise exception 'RESPUESTA_INVALIDA' using errcode = '22023';
  end if;

  select coalesce(sum(p.puntaje), 0),
         coalesce(sum(p.puntaje) filter (where
           array(select s.opcion_id from private.seleccion(p_respuestas) s where s.pregunta_id = p.id order by 1)
           = array(select k.opcion_id from public.respuestas_correctas k where k.pregunta_id = p.id order by 1)
         ), 0)
    into v_total, v_obtenido
  from public.preguntas p
  where p.evaluacion_id = p_evaluacion;

  if v_total = 0 then
    raise exception 'EVALUACION_VACIA' using errcode = 'P0001';
  end if;

  v_nota := round(100 * v_obtenido / v_total, 2);
  v_aprobado := v_nota >= v_ev.nota_aprobacion;

  insert into public.intentos (tenant_id, curso_id, inscripcion_id, evaluacion_id, numero, nota, aprobado)
  values (v_ev.tenant_id, v_ev.curso_id, v_insc, p_evaluacion, v_previos + 1, v_nota, v_aprobado)
  returning id into v_intento;

  insert into public.respuestas (tenant_id, intento_id, evaluacion_id, pregunta_id, opcion_id)
  select v_ev.tenant_id, v_intento, p_evaluacion, s.pregunta_id, s.opcion_id from private.seleccion(p_respuestas) s;

  -- Aprobar la evaluación FINAL emite el certificado (una sola vez).
  if v_aprobado and v_ev.modulo_id is null then
    loop
      begin
        insert into public.certificados (tenant_id, inscripcion_id, intento_id, codigo)
        values (v_ev.tenant_id, v_insc, v_intento, private.nuevo_codigo_certificado())
        on conflict (inscripcion_id) do nothing
        returning codigo into v_codigo;
        exit;
      exception when unique_violation then
        -- choque de código (casi imposible: 2^60 combinaciones): reintentar
      end;
    end loop;
    if v_codigo is null then
      select c.codigo into v_codigo from public.certificados c where c.inscripcion_id = v_insc;
    end if;
  end if;

  return query select v_intento, (v_previos + 1)::smallint, v_nota, v_aprobado,
                      v_ev.nota_aprobacion, (v_ev.max_intentos - v_previos - 1)::integer, v_codigo;
end;
$$;

revoke all on function public.enviar_intento(uuid, jsonb) from public;
grant execute on function public.enviar_intento(uuid, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- RPC pública: verificar un certificado por su código.
-- Devuelve solo lo necesario para comprobarlo (OWASP A08: integridad).
-- ---------------------------------------------------------------------
create function public.verificar_certificado(p_codigo text)
  returns table (codigo text, institucion text, curso text, alumno text, emitido_en timestamptz)
  language sql stable security definer set search_path = ''
as $$
  select c.codigo, t.nombre, cu.titulo, pe.nombre, c.emitido_en
  from public.certificados c
  join public.tenants t on t.id = c.tenant_id
  join public.inscripciones i on i.id = c.inscripcion_id
  join public.cursos cu on cu.id = i.curso_id
  join public.perfiles pe on pe.usuario_id = i.alumno_id
  where p_codigo ~ '^[A-F0-9]{4}(-[A-F0-9]{4}){3}$'
    and c.codigo = p_codigo
$$;
revoke all on function public.verificar_certificado(text) from public;
grant execute on function public.verificar_certificado(text) to anon, authenticated;
