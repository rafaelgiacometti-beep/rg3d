-- STAGING ONLY: core stock and internal order ledger. Requires schema.sql + cafe_catalog_staging.sql.
-- No public ordering, payment processing, or legacy cutover.
begin;
create table public.cnx_cafe_stock (
 organization_id uuid not null,
 product_id uuid not null,
 quantity integer not null default 0 check(quantity between 0 and 10000000),
 primary key(organization_id,product_id),
 foreign key(organization_id,product_id) references public.cnx_cafe_products(organization_id,id) on delete restrict
);
create table public.cnx_cafe_orders (
 organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
 id uuid not null default gen_random_uuid(),
 request_id uuid not null,
 created_by uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 total_cents bigint not null check(total_cents between 0 and 1000000000),
 status text not null default 'registered' check(status in ('registered')),
 primary key(organization_id,id), unique(organization_id,request_id)
);
create table public.cnx_cafe_order_lines (
 organization_id uuid not null,
 order_id uuid not null,
 product_id uuid not null,
 name_snapshot text not null,
 quantity integer not null check(quantity between 1 and 100),
 unit_price_cents integer not null check(unit_price_cents between 0 and 10000000),
 primary key(organization_id,order_id,product_id),
 foreign key(organization_id,order_id) references public.cnx_cafe_orders(organization_id,id) on delete restrict,
 foreign key(organization_id,product_id) references public.cnx_cafe_products(organization_id,id) on delete restrict
);
create table public.cnx_cafe_stock_movements (
 organization_id uuid not null,
 id uuid not null default gen_random_uuid(),
 product_id uuid not null,
 order_id uuid,
 request_id uuid not null,
 delta integer not null check(delta between -10000000 and 10000000 and delta<>0),
 balance_after integer not null check(balance_after between 0 and 10000000),
 reason text not null check(length(btrim(reason)) between 2 and 200),
 actor uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 primary key(organization_id,id),unique(organization_id,request_id,product_id),
 foreign key(organization_id,product_id) references public.cnx_cafe_products(organization_id,id) on delete restrict,
 foreign key(organization_id,order_id) references public.cnx_cafe_orders(organization_id,id) on delete restrict
);
alter table public.cnx_cafe_stock enable row level security;
alter table public.cnx_cafe_orders enable row level security;
alter table public.cnx_cafe_order_lines enable row level security;
alter table public.cnx_cafe_stock_movements enable row level security;
revoke all on public.cnx_cafe_stock,public.cnx_cafe_orders,public.cnx_cafe_order_lines,public.cnx_cafe_stock_movements from public,anon,authenticated;
grant select on public.cnx_cafe_stock,public.cnx_cafe_orders,public.cnx_cafe_order_lines,public.cnx_cafe_stock_movements to authenticated;
create policy cnx_cafe_stock_read on public.cnx_cafe_stock for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','edit'));
create policy cnx_cafe_orders_read on public.cnx_cafe_orders for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','manage') or (created_by=(select auth.uid()) and cnx_private.can_use_module(organization_id,'cafe','edit')));
create policy cnx_cafe_lines_read on public.cnx_cafe_order_lines for select to authenticated using(exists(select 1 from public.cnx_cafe_orders o where o.organization_id=cnx_cafe_order_lines.organization_id and o.id=cnx_cafe_order_lines.order_id));
create policy cnx_cafe_movements_read on public.cnx_cafe_stock_movements for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','manage'));

-- Private privileged operations serialize by organization, check module authorization,
-- calculate totals on the server and prevent negative stock and duplicate writes.
create function cnx_private.cafe_adjust_stock(p_org uuid,p_product uuid,p_delta integer,p_reason text,p_request uuid)
returns integer language plpgsql security definer set search_path='' as $$
declare v_balance integer; v_existing public.cnx_cafe_stock_movements%rowtype;
begin
 if auth.uid() is null or not cnx_private.can_use_module(p_org,'cafe','manage') then raise exception 'Access denied' using errcode='42501';end if;
 if p_product is null or p_request is null or p_delta is null or p_delta=0 or p_delta not between -10000000 and 10000000 or p_reason is null or length(btrim(p_reason)) not between 2 and 200 then raise exception 'Invalid stock movement' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_org::text,0));
 if not cnx_private.can_use_module(p_org,'cafe','manage') then raise exception 'Access denied' using errcode='42501';end if;
 select * into v_existing from public.cnx_cafe_stock_movements where organization_id=p_org and request_id=p_request and product_id=p_product;
 if found then
  if v_existing.delta<>p_delta or v_existing.reason<>btrim(p_reason) or v_existing.actor<>auth.uid() or v_existing.order_id is not null then raise exception 'Request mismatch' using errcode='22023';end if;
  return v_existing.balance_after;
 end if;
 if not exists(select 1 from public.cnx_cafe_products where organization_id=p_org and id=p_product) then raise exception 'Invalid product' using errcode='22023';end if;
 insert into public.cnx_cafe_stock(organization_id,product_id,quantity) values(p_org,p_product,0) on conflict do nothing;
 update public.cnx_cafe_stock set quantity=quantity+p_delta where organization_id=p_org and product_id=p_product and quantity+p_delta between 0 and 10000000 returning quantity into v_balance;
 if not found then raise exception 'Invalid stock balance' using errcode='22023';end if;
 insert into public.cnx_cafe_stock_movements(organization_id,product_id,request_id,delta,balance_after,reason,actor) values(p_org,p_product,p_request,p_delta,v_balance,btrim(p_reason),auth.uid());
 return v_balance;
end $$;

create function cnx_private.cafe_register_order(p_org uuid,p_request uuid,p_items jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_order uuid; v_creator uuid; v_total bigint:=0; v_item record; v_balance integer; v_product record;
begin
 if auth.uid() is null or not cnx_private.can_use_module(p_org,'cafe','edit') then raise exception 'Access denied' using errcode='42501';end if;
 if p_request is null or p_items is null or jsonb_typeof(p_items)<>'array' then raise exception 'Invalid order' using errcode='22023';end if;
 if jsonb_array_length(p_items) not between 1 and 50 then raise exception 'Invalid item count' using errcode='22023';end if;
 if exists(select 1 from jsonb_array_elements(p_items) x where jsonb_typeof(x) is distinct from 'object' or jsonb_typeof(x->'quantity') is distinct from 'number' or (x->>'quantity') !~ '^[0-9]{1,3}$' or jsonb_typeof(x->'product_id') is distinct from 'string' or (x->>'product_id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then raise exception 'Invalid item' using errcode='22023';end if;
 if exists(select 1 from jsonb_to_recordset(p_items) as x(product_id uuid,quantity integer) group by product_id having count(*)<>1 or min(quantity)<1 or max(quantity)>100) then raise exception 'Invalid or duplicate item' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_org::text,0));
 if not cnx_private.can_use_module(p_org,'cafe','edit') then raise exception 'Access denied' using errcode='42501';end if;
 select id,created_by into v_order,v_creator from public.cnx_cafe_orders where organization_id=p_org and request_id=p_request;
 if found then
  if v_creator<>auth.uid() or exists((select x.product_id,x.quantity from jsonb_to_recordset(p_items) as x(product_id uuid,quantity integer) except select l.product_id,l.quantity from public.cnx_cafe_order_lines l where l.organization_id=p_org and l.order_id=v_order) union all (select l.product_id,l.quantity from public.cnx_cafe_order_lines l where l.organization_id=p_org and l.order_id=v_order except select x.product_id,x.quantity from jsonb_to_recordset(p_items) as x(product_id uuid,quantity integer))) then raise exception 'Request mismatch' using errcode='22023';end if;
  return v_order;
 end if;
 -- Each product is locked so a concurrent price/activation change cannot alter the snapshot.
 for v_item in select * from jsonb_to_recordset(p_items) as x(product_id uuid,quantity integer) order by product_id loop
  select name,price_cents into v_product from public.cnx_cafe_products where organization_id=p_org and id=v_item.product_id and active for share;
  if not found then raise exception 'Invalid or inactive product' using errcode='22023';end if;
  v_total:=v_total+v_product.price_cents::bigint*v_item.quantity;
 end loop;
 if v_total>1000000000 then raise exception 'Order total exceeds limit' using errcode='22023';end if;
 insert into public.cnx_cafe_orders(organization_id,request_id,created_by,total_cents) values(p_org,p_request,auth.uid(),v_total) returning id into v_order;
 for v_item in select * from jsonb_to_recordset(p_items) as x(product_id uuid,quantity integer) order by product_id loop
  select name,price_cents into strict v_product from public.cnx_cafe_products where organization_id=p_org and id=v_item.product_id;
  update public.cnx_cafe_stock set quantity=quantity-v_item.quantity where organization_id=p_org and product_id=v_item.product_id and quantity>=v_item.quantity returning quantity into v_balance;
  if not found then raise exception 'Insufficient stock' using errcode='22023';end if;
  insert into public.cnx_cafe_order_lines values(p_org,v_order,v_item.product_id,v_product.name,v_item.quantity,v_product.price_cents);
  insert into public.cnx_cafe_stock_movements(organization_id,product_id,order_id,request_id,delta,balance_after,reason,actor) values(p_org,v_item.product_id,v_order,p_request,-v_item.quantity,v_balance,'Order registered',auth.uid());
 end loop;
 return v_order;
end $$;
revoke all on function cnx_private.cafe_adjust_stock(uuid,uuid,integer,text,uuid),cnx_private.cafe_register_order(uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function cnx_private.cafe_adjust_stock(uuid,uuid,integer,text,uuid),cnx_private.cafe_register_order(uuid,uuid,jsonb) to authenticated;
create function public.cnx_cafe_adjust_stock(p_org uuid,p_product uuid,p_delta integer,p_reason text,p_request uuid)
returns integer language sql security invoker set search_path='' as $$ select cnx_private.cafe_adjust_stock(p_org,p_product,p_delta,p_reason,p_request) $$;
create function public.cnx_cafe_register_order(p_org uuid,p_request uuid,p_items jsonb)
returns uuid language sql security invoker set search_path='' as $$ select cnx_private.cafe_register_order(p_org,p_request,p_items) $$;
revoke all on function public.cnx_cafe_adjust_stock(uuid,uuid,integer,text,uuid),public.cnx_cafe_register_order(uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function public.cnx_cafe_adjust_stock(uuid,uuid,integer,text,uuid),public.cnx_cafe_register_order(uuid,uuid,jsonb) to authenticated;
commit;
