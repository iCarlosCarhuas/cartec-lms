-- =====================================================================
-- 7. Gestión: lo que necesitan los paneles de docente y de admin.
--
-- Patrón: "RPC transaccional que RESPETA la RLS".
--   Todas estas funciones son SECURITY INVOKER: corren con los permisos
--   de quien llama, así que las políticas de las migraciones 1 a 4 se
--   siguen aplicando fila por fila. La función solo agrega lo que una
--   sola petición REST no puede dar:
--     * varias escrituras en UNA transacción (lección + contenido,
--       evaluación + preguntas + opciones + claves): o entra todo o nada;
--     * el "orden" siguiente calculado sin carreras (candado por curso);
--     * reglas que miran a varias filas (no quitar al último admin).
-- =====================================================================

-- ---------------------------------------------------------------------
-- Quién soy en esta institución (para que la app arme el menú por rol).
-- La app NO decide permisos con esto: solo muestra u oculta botones.
-- Quien decide es la RLS en cada petición (OWASP A01).
-- ---------------------------------------------------------------------
create function public.mi_contexto(p_slug text)
  returns table (tenant_id uuid, institucion text, nombre text, roles text[])
  language sql stable security invoker set search_path = ''
as $$
  select t.id, t.nombre, p.nombre,
         coalesce(array_agg(m.rol order by m.rol) filter (where m.rol is not null), '{}'::text[])
  from public.tenants t
  left join public.perfiles p on p.usuario_id = (select auth.uid())
  left join public.membresias m on m.tenant_id = t.id and m.usuario_id = (select auth.uid())
  where t.slug = p_slug
  group by t.id, t.nombre, p.nombre
$$;
revoke all on function public.mi_contexto(text) from public;
grant execute on function public.mi_contexto(text) to authenticated;

-- ---------------------------------------------------------------------
-- Cursos que gestiono (docente dueño o admin), con borradores incluidos.
-- ---------------------------------------------------------------------
create function public.cursos_que_gestiono(p_tenant uuid)
  returns table (curso_id uuid, titulo text, descripcion text, estado text, categoria text,
                 modulos bigint, lecciones bigint, evaluaciones bigint, inscritos bigint,
                 actualizado_en timestamptz)
  language sql stable security invoker set search_path = ''
as $$
  select c.id, c.titulo, c.descripcion, c.estado, cat.nombre,
         (select count(*) from public.modulos mo where mo.curso_id = c.id),
         (select count(*) from public.lecciones l where l.curso_id = c.id),
         (select count(*) from public.evaluaciones e where e.curso_id = c.id),
         (select count(*) from public.inscripciones i where i.curso_id = c.id and i.estado = 'activa'),
         c.actualizado_en
  from public.cursos c
  left join public.categorias cat on cat.id = c.categoria_id
  where c.tenant_id = p_tenant and private.gestiona_curso(c.id)
  order by c.actualizado_en desc, c.titulo
$$;
revoke all on function public.cursos_que_gestiono(uuid) from public;
grant execute on function public.cursos_que_gestiono(uuid) to authenticated;

-- Candado corto por curso: dos pestañas creando módulos a la vez no
-- chocan con el UNIQUE (curso_id, orden).
create function private.candado_curso(p_curso uuid) returns void
  language sql volatile set search_path = ''
as $$ select pg_advisory_xact_lock(hashtextextended('curso:' || p_curso::text, 0)) $$;
revoke all on function private.candado_curso(uuid) from public;
grant execute on function private.candado_curso(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- Crear módulo (al final del curso).
-- ---------------------------------------------------------------------
create function public.crear_modulo(p_curso uuid, p_titulo text)
  returns uuid
  language plpgsql volatile security invoker set search_path = ''
as $$
declare
  v_id uuid;
begin
  if not private.gestiona_curso(p_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  perform private.candado_curso(p_curso);
  insert into public.modulos (curso_id, titulo, orden)
  values (p_curso, btrim(p_titulo),
          coalesce((select max(orden) from public.modulos where curso_id = p_curso), 0) + 1)
  returning id into v_id;
  return v_id;
end;
$$;
revoke all on function public.crear_modulo(uuid, text) from public;
grant execute on function public.crear_modulo(uuid, text) to authenticated;

-- ---------------------------------------------------------------------
-- Crear lección + su contenido en una sola transacción.
-- ---------------------------------------------------------------------
create function public.crear_leccion(p_modulo uuid, p_titulo text, p_tipo text,
                                     p_duracion_min integer, p_cuerpo text, p_url_video text)
  returns uuid
  language plpgsql volatile security invoker set search_path = ''
as $$
declare
  v_curso uuid;
  v_id    uuid;
begin
  select curso_id into v_curso from public.modulos where id = p_modulo;  -- la RLS ya filtra
  if v_curso is null then
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  if not private.gestiona_curso(v_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  perform private.candado_curso(v_curso);
  insert into public.lecciones (modulo_id, titulo, tipo, duracion_min, orden)
  values (p_modulo, btrim(p_titulo), p_tipo, p_duracion_min,
          coalesce((select max(orden) from public.lecciones where modulo_id = p_modulo), 0) + 1)
  returning id into v_id;
  insert into public.contenidos_leccion (leccion_id, cuerpo, url_video)
  values (v_id, coalesce(p_cuerpo, ''), nullif(btrim(coalesce(p_url_video, '')), ''));
  return v_id;
end;
$$;
revoke all on function public.crear_leccion(uuid, text, text, integer, text, text) from public;
grant execute on function public.crear_leccion(uuid, text, text, integer, text, text) to authenticated;

-- ---------------------------------------------------------------------
-- Crear evaluación completa: preguntas, opciones y claves, atómico.
-- p_preguntas = [{"enunciado": "...", "puntaje": 1,
--                 "opciones": [{"texto": "...", "correcta": true}, ...]}, ...]
-- Las claves (respuestas_correctas) nunca viajan al alumno: este es el
-- único camino por el que el docente las escribe desde la app.
-- ---------------------------------------------------------------------
create function public.crear_evaluacion(p_curso uuid, p_modulo uuid, p_titulo text,
                                        p_nota_aprobacion numeric, p_max_intentos integer,
                                        p_preguntas jsonb)
  returns uuid
  language plpgsql volatile security invoker set search_path = ''
as $$
declare
  v_eval     uuid;
  v_pregunta uuid;
  v_opcion   uuid;
  p          record;
  o          record;
  v_correctas integer;
begin
  if not private.gestiona_curso(p_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if jsonb_typeof(p_preguntas) is distinct from 'array'
     or jsonb_array_length(p_preguntas) not between 1 and 100 then
    raise exception 'EVALUACION_INVALIDA: entre 1 y 100 preguntas' using errcode = '22023';
  end if;

  -- Validamos TODO antes de escribir: así el error que ve el docente es
  -- el de su formulario y no uno de la base a mitad de camino.
  for p in select e.value as v from jsonb_array_elements(p_preguntas) e loop
    if jsonb_typeof(p.v -> 'opciones') is distinct from 'array'
       or jsonb_array_length(p.v -> 'opciones') not between 2 and 8 then
      raise exception 'EVALUACION_INVALIDA: cada pregunta lleva entre 2 y 8 opciones' using errcode = '22023';
    end if;
    select count(*) into v_correctas
    from jsonb_array_elements(p.v -> 'opciones') x where (x ->> 'correcta')::boolean is true;
    if v_correctas = 0 then
      raise exception 'EVALUACION_INVALIDA: cada pregunta necesita al menos una opción correcta' using errcode = '22023';
    end if;
  end loop;
  if p_modulo is null and exists (select 1 from public.evaluaciones where curso_id = p_curso and modulo_id is null) then
    raise exception 'FINAL_EXISTE' using errcode = 'P0001';
  end if;

  insert into public.evaluaciones (curso_id, modulo_id, titulo, nota_aprobacion, max_intentos)
  values (p_curso, p_modulo, btrim(p_titulo), p_nota_aprobacion, p_max_intentos)
  returning id into v_eval;

  for p in select e.value as v, e.ordinality::smallint as n
           from jsonb_array_elements(p_preguntas) with ordinality e loop
    insert into public.preguntas (evaluacion_id, enunciado, puntaje, orden)
    values (v_eval, btrim(p.v ->> 'enunciado'), coalesce((p.v ->> 'puntaje')::numeric, 1), p.n)
    returning id into v_pregunta;

    for o in select e.value as v, e.ordinality::smallint as n
             from jsonb_array_elements(p.v -> 'opciones') with ordinality e loop
      insert into public.opciones (pregunta_id, texto, orden)
      values (v_pregunta, btrim(o.v ->> 'texto'), o.n)
      returning id into v_opcion;
      if (o.v ->> 'correcta')::boolean is true then
        insert into public.respuestas_correctas (pregunta_id, opcion_id) values (v_pregunta, v_opcion);
      end if;
    end loop;
  end loop;
  return v_eval;
end;
$$;
revoke all on function public.crear_evaluacion(uuid, uuid, text, numeric, integer, jsonb) from public;
grant execute on function public.crear_evaluacion(uuid, uuid, text, numeric, integer, jsonb) to authenticated;

-- ---------------------------------------------------------------------
-- Notas de un curso (docente dueño o admin): una fila por alumno.
-- ---------------------------------------------------------------------
create function public.notas_del_curso(p_curso uuid)
  returns table (alumno_id text, nombre text, inscrito_en timestamptz, lecciones_completadas bigint,
                 lecciones_total bigint, intentos bigint, mejor_nota numeric, aprobado boolean,
                 certificado text)
  language plpgsql stable security invoker set search_path = ''
as $$
begin
  if not private.gestiona_curso(p_curso) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  return query
    select i.alumno_id, coalesce(pf.nombre, 'Sin nombre'), i.creado_en,
           (select count(*) from public.progreso_lecciones pl where pl.inscripcion_id = i.id),
           (select count(*) from public.lecciones l where l.curso_id = p_curso),
           (select count(*) from public.intentos it where it.inscripcion_id = i.id),
           (select max(it.nota) from public.intentos it where it.inscripcion_id = i.id),
           coalesce((select bool_or(it.aprobado) from public.intentos it where it.inscripcion_id = i.id), false),
           (select c.codigo from public.certificados c where c.inscripcion_id = i.id)
    from public.inscripciones i
    left join public.perfiles pf on pf.usuario_id = i.alumno_id
    where i.curso_id = p_curso and i.estado = 'activa'
    order by pf.nombre nulls last, i.creado_en;
end;
$$;
revoke all on function public.notas_del_curso(uuid) from public;
grant execute on function public.notas_del_curso(uuid) to authenticated;

-- ---------------------------------------------------------------------
-- Miembros de la institución (solo admin).
-- ---------------------------------------------------------------------
create function public.miembros_institucion(p_tenant uuid)
  returns table (usuario_id text, nombre text, roles text[], desde timestamptz)
  language plpgsql stable security invoker set search_path = ''
as $$
begin
  if not private.tengo_rol(p_tenant, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  return query
    select m.usuario_id, coalesce(pf.nombre, 'Sin nombre'),
           array_agg(m.rol order by m.rol), min(m.creado_en)
    from public.membresias m
    left join public.perfiles pf on pf.usuario_id = m.usuario_id
    where m.tenant_id = p_tenant
    group by m.usuario_id, pf.nombre
    order by pf.nombre nulls last;
end;
$$;
revoke all on function public.miembros_institucion(uuid) from public;
grant execute on function public.miembros_institucion(uuid) to authenticated;

-- Dar y quitar roles. La RLS de membresias ya exige ser admin; aquí se
-- agrega la regla de varias filas: la institución nunca queda sin admin.
create function public.asignar_rol(p_tenant uuid, p_usuario text, p_rol text)
  returns void
  language plpgsql volatile security invoker set search_path = ''
as $$
begin
  if not private.tengo_rol(p_tenant, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  if not exists (select 1 from public.membresias where tenant_id = p_tenant and usuario_id = p_usuario) then
    -- Solo se dan roles a personas que ya pertenecen a la institución.
    raise exception 'NO_EXISTE' using errcode = 'P0002';
  end if;
  insert into public.membresias (tenant_id, usuario_id, rol)
  values (p_tenant, p_usuario, p_rol)
  on conflict (tenant_id, usuario_id, rol) do nothing;
end;
$$;
revoke all on function public.asignar_rol(uuid, text, text) from public;
grant execute on function public.asignar_rol(uuid, text, text) to authenticated;

create function public.quitar_rol(p_tenant uuid, p_usuario text, p_rol text)
  returns void
  language plpgsql volatile security invoker set search_path = ''
as $$
begin
  if not private.tengo_rol(p_tenant, array['admin']) then
    raise exception 'NO_AUTORIZADO' using errcode = '42501';
  end if;
  -- Candado por institución: dos admins quitándose el rol a la vez no
  -- pueden dejarla sin ninguno.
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
revoke all on function public.quitar_rol(uuid, text, text) from public;
grant execute on function public.quitar_rol(uuid, text, text) to authenticated;
