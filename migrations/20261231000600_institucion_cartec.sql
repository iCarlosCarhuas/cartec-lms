-- =====================================================================
-- Migración 6: datos de referencia de Academia CARTEC.
-- La institución y sus categorías deben existir en TODOS los entornos
-- (preview y production), por eso van en una migración y no en seed.sql.
-- Una nueva academia (SaaS) se agregaría con una fila más en tenants.
-- =====================================================================
insert into public.tenants (id, slug, nombre, registro_abierto)
values ('02e3e1e7-b507-58c9-80ed-112cc0719d84', 'cartec', 'Academia CARTEC', true)
on conflict (id) do nothing;

insert into public.categorias (id, tenant_id, nombre) values
  ('e1890181-b3e3-5e4c-a321-767c7cd61734', '02e3e1e7-b507-58c9-80ed-112cc0719d84', 'Ciencia'),
  ('91076109-56fb-584f-b505-4dfa0e0e40fa', '02e3e1e7-b507-58c9-80ed-112cc0719d84', 'Matemática'),
  ('32decaa6-7faf-5f04-a300-cb691ea32e2e', '02e3e1e7-b507-58c9-80ed-112cc0719d84', 'Física')
on conflict (id) do nothing;
