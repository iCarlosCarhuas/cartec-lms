-- =====================================================================
-- Arreglo: la marca de agua mostraba el correo como "(correo,t)" porque
-- private.mi_correo() devuelve dos valores (correo, verificado) y se
-- guardaba la fila entera. Ahora se toma solo el correo.
-- =====================================================================

create or replace function public.abrir_material(p_material uuid)
  returns table (marca text)
  language plpgsql volatile security definer set search_path = ''
as $$
declare
  v_uid    text := (select auth.uid());
  v_m      record;
  v_nombre text;
  v_correo text;
begin
  if v_uid is null then
    raise exception 'SIN_SESION';
  end if;
  select m.id, m.tenant_id, m.curso_id into v_m
    from public.materiales m
   where m.id = p_material and m.estado = 'listo'
     and (private.inscrito_en(m.curso_id) or private.gestiona_curso(m.curso_id));
  if v_m.id is null then
    -- Mismo error si no existe o no te corresponde (no revela nada).
    raise exception 'NO_EXISTE';
  end if;
  if (select count(*) from public.accesos_material a
       where a.usuario_id = v_uid and a.abierto_en > now() - interval '1 hour') >= private.max_aperturas_por_hora() then
    raise exception 'DEMASIADAS_APERTURAS';
  end if;
  insert into public.accesos_material (tenant_id, curso_id, material_id, usuario_id)
    values (v_m.tenant_id, v_m.curso_id, v_m.id, v_uid);
  select p.nombre into v_nombre from public.perfiles p where p.usuario_id = v_uid;
  select c.email into v_correo from private.mi_correo() c;
  return query select concat_ws(' · ', nullif(v_nombre, ''), nullif(v_correo, ''),
                                to_char(now() at time zone 'America/Lima', 'DD/MM/YYYY HH24:MI'));
end;
$$;
