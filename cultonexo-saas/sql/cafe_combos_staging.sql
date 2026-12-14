-- STAGING ONLY. Run after cafe_operations_staging.sql.
-- Custom food + drink combos and untracked stock; no public checkout yet.
begin;
alter table public.cnx_cafe_products alter column price_cents drop not null;
alter table public.cnx_cafe_products add column stock_tracked boolean not null default true;
alter table public.cnx_cafe_products add column combo_eligible boolean not null default false;
grant insert(combo_eligible),update(combo_eligible) on public.cnx_cafe_products to authenticated;
alter table public.cnx_cafe_orders add column request_items jsonb not null default '[]'::jsonb;

create table public.cnx_cafe_combos (
 organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
 id uuid not null default gen_random_uuid(),
 name text not null check(length(btrim(name)) between 1 and 120),
 description text not null default '' check(length(description)<=500),
 price_cents integer not null check(price_cents between 0 and 10000000),
 active boolean not null default false,
 stock_qty integer check(stock_qty between 0 and 10000000),
 sort_order integer not null default 0,
 primary key(organization_id,id)
);
create table public.cnx_cafe_order_combo_lines (
 organization_id uuid not null,order_id uuid not null,combo_id uuid not null,
 food_id uuid not null,drink_id uuid not null,
 combo_name text not null,food_name text not null,drink_name text not null,
 quantity integer not null check(quantity between 1 and 100),
 unit_price_cents integer not null check(unit_price_cents between 0 and 10000000),
 primary key(organization_id,order_id,combo_id,food_id,drink_id),
 check(food_id<>drink_id),
 foreign key(organization_id,order_id) references public.cnx_cafe_orders(organization_id,id) on delete restrict,
 foreign key(organization_id,combo_id) references public.cnx_cafe_combos(organization_id,id) on delete restrict,
 foreign key(organization_id,food_id) references public.cnx_cafe_products(organization_id,id) on delete restrict,
 foreign key(organization_id,drink_id) references public.cnx_cafe_products(organization_id,id) on delete restrict
);
create table public.cnx_cafe_combo_movements (
 organization_id uuid not null,combo_id uuid not null,order_id uuid not null,
 delta integer not null check(delta<0),balance_after integer not null check(balance_after>=0),
 created_at timestamptz not null default now(),
 primary key(organization_id,combo_id,order_id),
 foreign key(organization_id,combo_id) references public.cnx_cafe_combos(organization_id,id) on delete restrict,
 foreign key(organization_id,order_id) references public.cnx_cafe_orders(organization_id,id) on delete restrict
);
alter table public.cnx_cafe_combos enable row level security;
alter table public.cnx_cafe_order_combo_lines enable row level security;
alter table public.cnx_cafe_combo_movements enable row level security;
revoke all on public.cnx_cafe_combos,public.cnx_cafe_order_combo_lines,public.cnx_cafe_combo_movements from public,anon,authenticated;
grant select on public.cnx_cafe_combos,public.cnx_cafe_order_combo_lines,public.cnx_cafe_combo_movements to authenticated;
grant insert(organization_id,name,description,price_cents,active,sort_order),update(name,description,price_cents,active,sort_order) on public.cnx_cafe_combos to authenticated;
create policy cnx_cafe_combo_read on public.cnx_cafe_combos for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','view'));
create policy cnx_cafe_combo_insert on public.cnx_cafe_combos for insert to authenticated with check(cnx_private.can_use_module(organization_id,'cafe','manage'));
create policy cnx_cafe_combo_update on public.cnx_cafe_combos for update to authenticated using(cnx_private.can_use_module(organization_id,'cafe','manage')) with check(cnx_private.can_use_module(organization_id,'cafe','manage'));
create policy cnx_cafe_combo_lines_read on public.cnx_cafe_order_combo_lines for select to authenticated using(exists(select 1 from public.cnx_cafe_orders o where o.organization_id=cnx_cafe_order_combo_lines.organization_id and o.id=cnx_cafe_order_combo_lines.order_id));
create policy cnx_cafe_combo_movements_read on public.cnx_cafe_combo_movements for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','manage'));

-- Existing stock adjustment is retained as a private helper; the public wrapper
-- must reject changes to untracked products. Only the guarded entry point is callable.
alter function cnx_private.cafe_adjust_stock(uuid,uuid,integer,text,uuid) rename to cafe_adjust_tracked_stock_internal;
revoke all on function cnx_private.cafe_adjust_tracked_stock_internal(uuid,uuid,integer,text,uuid) from public,anon,authenticated;
create function cnx_private.cafe_adjust_stock(p_org uuid,p_product uuid,p_delta integer,p_reason text,p_request uuid)
returns integer language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not cnx_private.can_use_module(p_org,'cafe','manage') then raise exception 'Access denied' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_org::text,0));
 if not exists(select 1 from public.cnx_cafe_products where organization_id=p_org and id=p_product and stock_tracked) then raise exception 'Product not tracked' using errcode='22023';end if;
 return cnx_private.cafe_adjust_tracked_stock_internal(p_org,p_product,p_delta,p_reason,p_request);
end $$;
revoke all on function cnx_private.cafe_adjust_stock(uuid,uuid,integer,text,uuid) from public,anon,authenticated;
grant execute on function cnx_private.cafe_adjust_stock(uuid,uuid,integer,text,uuid) to authenticated;
create or replace function public.cnx_cafe_adjust_stock(p_org uuid,p_product uuid,p_delta integer,p_reason text,p_request uuid)
returns integer language sql security invoker set search_path='' as $$ select cnx_private.cafe_adjust_stock(p_org,p_product,p_delta,p_reason,p_request) $$;

create or replace function cnx_private.cafe_register_order(p_org uuid,p_request uuid,p_items jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_order uuid; v_creator uuid; v_total bigint:=0; v_norm jsonb; v_old jsonb;
 v_item record; v_product record; v_food record; v_drink record; v_combo record; v_balance integer;
begin
 if auth.uid() is null or not cnx_private.can_use_module(p_org,'cafe','edit') then raise exception 'Access denied' using errcode='42501';end if;
 if p_request is null or p_items is null or jsonb_typeof(p_items)<>'array' then raise exception 'Invalid order' using errcode='22023';end if;
 if jsonb_array_length(p_items) not between 1 and 50 then raise exception 'Invalid item count' using errcode='22023';end if;
 if exists(select 1 from jsonb_array_elements(p_items) x where jsonb_typeof(x) is distinct from 'object'
  or coalesce(x->>'kind','unit') not in ('unit','combo')
  or jsonb_typeof(x->'quantity') is distinct from 'number' or (x->>'quantity') !~ '^[0-9]{1,3}$'
  or (coalesce(x->>'kind','unit')='unit' and (jsonb_typeof(x->'product_id') is distinct from 'string' or (x->>'product_id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'))
  or (coalesce(x->>'kind','unit')='combo' and (jsonb_typeof(x->'combo_id') is distinct from 'string' or jsonb_typeof(x->'food_id') is distinct from 'string' or jsonb_typeof(x->'drink_id') is distinct from 'string'
  or (x->>'combo_id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' or (x->>'food_id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$' or (x->>'drink_id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$'))) then raise exception 'Invalid item' using errcode='22023';end if;
 with normalized as (
 select case when coalesce(x->>'kind','unit')='unit'
   then jsonb_build_object('kind','unit','product_id',(x->>'product_id')::uuid,'quantity',(x->>'quantity')::int)
   else jsonb_build_object('kind','combo','combo_id',(x->>'combo_id')::uuid,'food_id',(x->>'food_id')::uuid,'drink_id',(x->>'drink_id')::uuid,'quantity',(x->>'quantity')::int) end as item
 from jsonb_array_elements(p_items) x
 ) select jsonb_agg(item order by item::text) into v_norm from normalized;
 if exists(select 1 from jsonb_array_elements(v_norm) x group by x-'quantity' having count(*)<>1 or min((x->>'quantity')::int)<1 or max((x->>'quantity')::int)>100) then raise exception 'Invalid or duplicate item' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_org::text,0));
 if not cnx_private.can_use_module(p_org,'cafe','edit') then raise exception 'Access denied' using errcode='42501';end if;
 select id,created_by,request_items into v_order,v_creator,v_old from public.cnx_cafe_orders where organization_id=p_org and request_id=p_request;
 if found then
  if v_creator<>auth.uid() or v_old<>v_norm then raise exception 'Request mismatch' using errcode='22023';end if;
  return v_order;
 end if;
 insert into public.cnx_cafe_orders(organization_id,request_id,created_by,total_cents,request_items) values(p_org,p_request,auth.uid(),0,v_norm) returning id into v_order;
 for v_item in select * from jsonb_to_recordset(v_norm) as x(kind text,product_id uuid,combo_id uuid,food_id uuid,drink_id uuid,quantity integer) loop
  if v_item.kind='unit' then
   select name,price_cents into v_product from public.cnx_cafe_products where organization_id=p_org and id=v_item.product_id and active and price_cents is not null for share;
   if not found then raise exception 'Invalid product' using errcode='22023';end if;
   v_total:=v_total+v_product.price_cents::bigint*v_item.quantity;
   insert into public.cnx_cafe_order_lines values(p_org,v_order,v_item.product_id,v_product.name,v_item.quantity,v_product.price_cents);
  else
   select name,price_cents into v_combo from public.cnx_cafe_combos where organization_id=p_org and id=v_item.combo_id and active for share;
   if not found then raise exception 'Invalid combo' using errcode='22023';end if;
   select name into v_food from public.cnx_cafe_products where organization_id=p_org and id=v_item.food_id and active and category='food' and combo_eligible for share;
   if not found then raise exception 'Invalid combo food' using errcode='22023';end if;
   select name into v_drink from public.cnx_cafe_products where organization_id=p_org and id=v_item.drink_id and active and category='drink' and combo_eligible for share;
   if not found then raise exception 'Invalid combo drink' using errcode='22023';end if;
   v_total:=v_total+v_combo.price_cents::bigint*v_item.quantity;
   insert into public.cnx_cafe_order_combo_lines values(p_org,v_order,v_item.combo_id,v_item.food_id,v_item.drink_id,v_combo.name,v_food.name,v_drink.name,v_item.quantity,v_combo.price_cents);
  end if;
 end loop;
 if v_total>1000000000 then raise exception 'Order total exceeds limit' using errcode='22023';end if;
 for v_item in
  with lines as (select * from jsonb_to_recordset(v_norm) as x(kind text,product_id uuid,combo_id uuid,food_id uuid,drink_id uuid,quantity integer)),
  demand as (select product_id,quantity from lines where kind='unit' union all select food_id,quantity from lines where kind='combo' union all select drink_id,quantity from lines where kind='combo')
  select d.product_id,sum(d.quantity)::int as quantity from demand d join public.cnx_cafe_products p on p.organization_id=p_org and p.id=d.product_id and p.stock_tracked group by d.product_id order by d.product_id
 loop
  update public.cnx_cafe_stock set quantity=quantity-v_item.quantity where organization_id=p_org and product_id=v_item.product_id and quantity>=v_item.quantity returning quantity into v_balance;
  if not found then raise exception 'Insufficient stock' using errcode='22023';end if;
  insert into public.cnx_cafe_stock_movements(organization_id,product_id,order_id,request_id,delta,balance_after,reason,actor) values(p_org,v_item.product_id,v_order,p_request,-v_item.quantity,v_balance,'Order registered',auth.uid());
 end loop;
 for v_item in select x.combo_id,sum(x.quantity)::int as quantity from jsonb_to_recordset(v_norm) as x(kind text,combo_id uuid,quantity integer) join public.cnx_cafe_combos c on c.organization_id=p_org and c.id=x.combo_id and c.stock_qty is not null where x.kind='combo' group by x.combo_id order by x.combo_id loop
  update public.cnx_cafe_combos set stock_qty=stock_qty-v_item.quantity where organization_id=p_org and id=v_item.combo_id and stock_qty>=v_item.quantity returning stock_qty into v_balance;
  if not found then raise exception 'Insufficient combo stock' using errcode='22023';end if;
  insert into public.cnx_cafe_combo_movements(organization_id,combo_id,order_id,delta,balance_after) values(p_org,v_item.combo_id,v_order,-v_item.quantity,v_balance);
 end loop;
 update public.cnx_cafe_orders set total_cents=v_total where organization_id=p_org and id=v_order;
 return v_order;
end $$;
commit;
