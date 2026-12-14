-- CultoNexo SaaS: initial native cafe catalog, phase 1.
-- STAGING ONLY: run after schema.sql on a dedicated test database.
-- Not a migration of legacy data, orders, stock, payments or authentication.
begin;

create table public.cnx_cafe_settings (
  organization_id uuid primary key references public.cnx_organizations(id) on delete restrict,
  display_name text not null check(length(btrim(display_name)) between 2 and 120),
  orders_open boolean not null default false
);
create table public.cnx_cafe_products (
  organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
  id uuid not null default gen_random_uuid(),
  name text not null check(length(btrim(name)) between 1 and 120),
  category text not null check(length(btrim(category)) between 1 and 80),
  price_cents integer not null check(price_cents between 0 and 10000000),
  active boolean not null default false,
  sort_order integer not null default 0,
  primary key(organization_id,id)
);
alter table public.cnx_cafe_settings enable row level security;
alter table public.cnx_cafe_products enable row level security;

revoke all on public.cnx_cafe_settings, public.cnx_cafe_products from public, anon, authenticated;
grant select on public.cnx_cafe_settings, public.cnx_cafe_products to authenticated;
grant insert(organization_id,display_name) on public.cnx_cafe_settings to authenticated;
grant update(display_name) on public.cnx_cafe_settings to authenticated;
grant insert(organization_id,name,category,price_cents,active,sort_order) on public.cnx_cafe_products to authenticated;
grant update(name,category,price_cents,active,sort_order) on public.cnx_cafe_products to authenticated;

create policy cnx_cafe_settings_read on public.cnx_cafe_settings
  for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','view'));
create policy cnx_cafe_settings_insert on public.cnx_cafe_settings
  for insert to authenticated with check(cnx_private.can_use_module(organization_id,'cafe','manage'));
create policy cnx_cafe_settings_update on public.cnx_cafe_settings
  for update to authenticated using(cnx_private.can_use_module(organization_id,'cafe','manage'))
  with check(cnx_private.can_use_module(organization_id,'cafe','manage'));

create policy cnx_cafe_products_read on public.cnx_cafe_products
  for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','view'));
create policy cnx_cafe_products_insert on public.cnx_cafe_products
  for insert to authenticated with check(cnx_private.can_use_module(organization_id,'cafe','manage'));
create policy cnx_cafe_products_update on public.cnx_cafe_products
  for update to authenticated using(cnx_private.can_use_module(organization_id,'cafe','manage'))
  with check(cnx_private.can_use_module(organization_id,'cafe','manage'));

-- No direct anonymous access, deletion, organization reassignment, or opening orders.
-- Public menus and transactional orders require separate scoped server endpoints.
commit;
