-- Auditoría estática del esquema (similar a "aws amplifygen3 db lint").
\set ON_ERROR_STOP on
do $$
declare r record; problemas int := 0;
begin
  -- 1. Toda tabla de public tiene RLS activa
  for r in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind in ('r','p') and not c.relrowsecurity loop
    raise warning 'Tabla sin RLS: %', r.relname; problemas := problemas + 1;
  end loop;
  -- 2. Toda vista de public es security_invoker
  for r in select c.relname from pg_class c join pg_namespace n on n.oid = c.relnamespace
           where n.nspname = 'public' and c.relkind = 'v'
             and not coalesce('security_invoker=true' = any(c.reloptions), false) loop
    raise warning 'Vista sin security_invoker: %', r.relname; problemas := problemas + 1;
  end loop;
  -- 3. Toda función nuestra fija search_path
  for r in select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public','private')
             and not exists (select 1 from unnest(coalesce(p.proconfig, '{}')) c where c like 'search_path=%') loop
    raise warning 'Función sin search_path: %', r.proname; problemas := problemas + 1;
  end loop;
  -- 4. Ninguna función security definer es ejecutable por PUBLIC
  for r in select p.proname from pg_proc p join pg_namespace n on n.oid = p.pronamespace
           where n.nspname in ('public','private') and p.prosecdef
             and has_function_privilege('public', p.oid, 'execute') loop
    raise warning 'Función definer abierta a PUBLIC: %', r.proname; problemas := problemas + 1;
  end loop;
  -- 5. Toda FK tiene un índice que empieza por sus columnas
  for r in select c.conrelid::regclass as tabla, c.conname from pg_constraint c
           join pg_namespace n on n.oid = c.connamespace
           where c.contype = 'f' and n.nspname = 'public'
             and not exists (select 1 from pg_index i where i.indrelid = c.conrelid
                             and (i.indkey::int2[])[0:array_length(c.conkey,1)-1] = c.conkey) loop
    raise warning 'FK sin índice: % (%)', r.tabla, r.conname; problemas := problemas + 1;
  end loop;
  if problemas > 0 then raise exception '% problemas en la auditoría', problemas; end if;
  raise notice 'Auditoría del esquema: sin problemas';
end $$;
