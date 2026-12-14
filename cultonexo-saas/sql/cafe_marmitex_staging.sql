-- STAGING ONLY: native Marmitex staff reservations and shared Cafe stock.
-- Public QR reservation is intentionally not exposed until a hardened gateway exists.
begin;
alter table public.cnx_cafe_orders add column channel text not null default 'cafe' check(channel in ('cafe','marmitex'));
alter table public.cnx_cafe_orders drop constraint cnx_cafe_orders_status_check;
alter table public.cnx_cafe_orders add constraint cnx_cafe_orders_status_check check(status in ('registered','paid','preparing','ready','delivered','cancelled'));
alter table public.cnx_cafe_order_events drop constraint cnx_cafe_order_events_action_check;
alter table public.cnx_cafe_order_events add constraint cnx_cafe_order_events_action_check check(action in ('pay','start','ready','deliver','mx_pay','mx_cancel','mx_deliver'));

create table public.cnx_mx_weeks(
 organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
 id uuid not null default gen_random_uuid(),pickup_date date not null,order_cutoff timestamptz not null,
 pickup_note text not null default '' check(length(pickup_note)<=500),
 orders_open boolean not null default false,
 primary key(organization_id,id),unique(organization_id,pickup_date)
);
create table public.cnx_mx_items(
 organization_id uuid not null,week_id uuid not null,id uuid not null default gen_random_uuid(),
 product_id uuid not null,name text not null check(length(btrim(name)) between 1 and 120),
 description text not null default '' check(length(description)<=500),
 price_cents integer not null check(price_cents between 0 and 10000000),
 capacity integer check(capacity between 1 and 10000000),
 reserved_qty integer not null default 0 check(reserved_qty between 0 and 10000000),
 active boolean not null default false,
 primary key(organization_id,id),unique(organization_id,week_id,id),
 check(capacity is null or reserved_qty<=capacity),
 foreign key(organization_id,week_id) references public.cnx_mx_weeks(organization_id,id) on delete restrict,
 foreign key(organization_id,product_id) references public.cnx_cafe_products(organization_id,id) on delete restrict
);
create table cnx_private.mx_reservations(
 organization_id uuid not null,order_id uuid not null,week_id uuid not null,
 customer_name text not null check(length(btrim(customer_name)) between 2 and 100),
 primary key(organization_id,order_id),
 foreign key(organization_id,order_id) references public.cnx_cafe_orders(organization_id,id) on delete restrict,
 foreign key(organization_id,week_id) references public.cnx_mx_weeks(organization_id,id) on delete restrict
);
create table cnx_private.mx_lines(
 organization_id uuid not null,order_id uuid not null,week_id uuid not null,item_id uuid not null,product_id uuid not null,
 item_name text not null,quantity integer not null check(quantity between 1 and 100),
 price_cents integer not null check(price_cents between 0 and 10000000),
 primary key(organization_id,order_id,item_id),
 foreign key(organization_id,order_id) references cnx_private.mx_reservations(organization_id,order_id) on delete restrict,
 foreign key(organization_id,week_id,item_id) references public.cnx_mx_items(organization_id,week_id,id) on delete restrict,
 foreign key(organization_id,product_id) references public.cnx_cafe_products(organization_id,id) on delete restrict
);
alter table public.cnx_mx_weeks enable row level security;
alter table public.cnx_mx_items enable row level security;
alter table cnx_private.mx_reservations enable row level security;
alter table cnx_private.mx_lines enable row level security;
revoke all on public.cnx_mx_weeks,public.cnx_mx_items,cnx_private.mx_reservations,cnx_private.mx_lines from public,anon,authenticated;
grant select on public.cnx_mx_weeks,public.cnx_mx_items to authenticated;
grant insert(organization_id,pickup_date,order_cutoff,pickup_note,orders_open),update(order_cutoff,pickup_note,orders_open) on public.cnx_mx_weeks to authenticated;
grant insert(organization_id,week_id,product_id,name,description,price_cents,capacity,active),update(name,description,price_cents,capacity,active) on public.cnx_mx_items to authenticated;
create policy cnx_mx_week_read on public.cnx_mx_weeks for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','view'));
create policy cnx_mx_week_insert on public.cnx_mx_weeks for insert to authenticated with check(cnx_private.can_use_module(organization_id,'cafe','manage'));
create policy cnx_mx_week_update on public.cnx_mx_weeks for update to authenticated using(cnx_private.can_use_module(organization_id,'cafe','manage')) with check(cnx_private.can_use_module(organization_id,'cafe','manage'));
create policy cnx_mx_item_read on public.cnx_mx_items for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','view'));
create policy cnx_mx_item_insert on public.cnx_mx_items for insert to authenticated with check(cnx_private.can_use_module(organization_id,'cafe','manage'));
create policy cnx_mx_item_update on public.cnx_mx_items for update to authenticated using(cnx_private.can_use_module(organization_id,'cafe','manage')) with check(cnx_private.can_use_module(organization_id,'cafe','manage'));
create policy cnx_mx_reservation_deny on cnx_private.mx_reservations as restrictive for all to anon,authenticated using(false) with check(false);
create policy cnx_mx_lines_deny on cnx_private.mx_lines as restrictive for all to anon,authenticated using(false) with check(false);

-- Separate Cafe and Marmitex operational queues, prevent bypass through Cafe transitions.
alter function cnx_private.cafe_transition(uuid,uuid,uuid,text,bigint,text) rename to cafe_transition_internal;
revoke all on function cnx_private.cafe_transition_internal(uuid,uuid,uuid,text,bigint,text) from public,anon,authenticated;
create function cnx_private.cafe_transition(p_org uuid,p_order uuid,p_request uuid,p_action text,p_amount bigint default null,p_method text default null)
returns text language plpgsql security definer set search_path='' as $$
begin
 if not cnx_private.cafe_staff_allowed(p_org,case when p_action='pay' then 'cashier' else 'kitchen' end) then raise exception 'Access denied' using errcode='42501';end if;
 if not exists(select 1 from public.cnx_cafe_orders where organization_id=p_org and id=p_order and channel='cafe') then raise exception 'Order unavailable' using errcode='22023';end if;
 return cnx_private.cafe_transition_internal(p_org,p_order,p_request,p_action,p_amount,p_method);
end $$;
revoke all on function cnx_private.cafe_transition(uuid,uuid,uuid,text,bigint,text) from public,anon,authenticated;
grant execute on function cnx_private.cafe_transition(uuid,uuid,uuid,text,bigint,text) to authenticated;
create or replace function public.cnx_cafe_transition(p_org uuid,p_order uuid,p_request uuid,p_action text,p_amount bigint default null,p_method text default null)
returns text language sql security invoker set search_path='' as $$ select cnx_private.cafe_transition(p_org,p_order,p_request,p_action,p_amount,p_method) $$;
-- Preserve the existing queue implementation but exclude Marmitex before applying its limit.
do $migration$
declare d text;
begin
 select pg_get_functiondef('cnx_private.cafe_queue(uuid,text)'::regprocedure) into d;
 if position('from public.cnx_cafe_orders o where o.organization_id=p_org' in d)=0 then raise exception 'Cafe queue definition changed';end if;
 execute replace(d,'from public.cnx_cafe_orders o where o.organization_id=p_org','from public.cnx_cafe_orders o where o.organization_id=p_org and o.channel=''cafe''');
end $migration$;

create function cnx_private.mx_reserve(p_org uuid,p_week uuid,p_request uuid,p_name text,p_items jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare v_order uuid;v_creator uuid;v_old jsonb;v_norm jsonb;v_total bigint:=0;v_item record;v_menu record;v_balance integer;
begin
 if not cnx_private.cafe_staff_allowed(p_org,'cashier') then raise exception 'Access denied' using errcode='42501';end if;
 if p_week is null or p_request is null or p_name is null or length(btrim(p_name)) not between 2 and 100 or p_items is null or jsonb_typeof(p_items)<>'array' then raise exception 'Invalid reservation' using errcode='22023';end if;
 if jsonb_array_length(p_items) not between 1 and 50 then raise exception 'Invalid item count' using errcode='22023';end if;
 if exists(select 1 from jsonb_array_elements(p_items) x where jsonb_typeof(x) is distinct from 'object' or jsonb_typeof(x->'quantity') is distinct from 'number' or (x->>'quantity') !~ '^[0-9]{1,3}$' or jsonb_typeof(x->'item_id') is distinct from 'string' or (x->>'item_id') !~* '^[0-9a-f]{8}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{4}-[0-9a-f]{12}$') then raise exception 'Invalid item' using errcode='22023';end if;
 if exists(select 1 from jsonb_to_recordset(p_items) as x(item_id uuid,quantity integer) group by item_id having count(*)<>1 or min(quantity)<1 or max(quantity)>100) then raise exception 'Invalid or duplicate item' using errcode='22023';end if;
 select jsonb_agg(jsonb_build_object('item_id',item_id,'quantity',quantity) order by item_id) into v_norm from jsonb_to_recordset(p_items) as x(item_id uuid,quantity integer);
 perform pg_advisory_xact_lock(hashtextextended(p_org::text,0));
 if not cnx_private.cafe_staff_allowed(p_org,'cashier') then raise exception 'Access denied' using errcode='42501';end if;
 select id,created_by,request_items into v_order,v_creator,v_old from public.cnx_cafe_orders where organization_id=p_org and request_id=p_request;
 if found then
  if v_creator<>auth.uid() or v_old<>v_norm or not exists(select 1 from cnx_private.mx_reservations where organization_id=p_org and order_id=v_order and week_id=p_week and customer_name=btrim(p_name)) then raise exception 'Request mismatch' using errcode='22023';end if;
  return v_order;
 end if;
 if not exists(select 1 from public.cnx_mx_weeks where organization_id=p_org and id=p_week and orders_open and order_cutoff>now() and pickup_date>= (now() at time zone 'Europe/Lisbon')::date for share) then raise exception 'Reservations closed' using errcode='22023';end if;
 insert into public.cnx_cafe_orders(organization_id,request_id,created_by,total_cents,request_items,channel) values(p_org,p_request,auth.uid(),0,v_norm,'marmitex') returning id into v_order;
 insert into cnx_private.mx_reservations values(p_org,v_order,p_week,btrim(p_name));
 for v_item in select * from jsonb_to_recordset(v_norm) as x(item_id uuid,quantity integer) order by item_id loop
  select i.id,i.product_id,i.name,i.price_cents into v_menu from public.cnx_mx_items i join public.cnx_cafe_products p on p.organization_id=i.organization_id and p.id=i.product_id where i.organization_id=p_org and i.week_id=p_week and i.id=v_item.item_id and i.active and p.active for update of i for share of p;
  if not found then raise exception 'Invalid menu item' using errcode='22023';end if;
  update public.cnx_mx_items set reserved_qty=reserved_qty+v_item.quantity where organization_id=p_org and id=v_item.item_id and reserved_qty+v_item.quantity<=10000000 and (capacity is null or reserved_qty+v_item.quantity<=capacity);
  if not found then raise exception 'Capacity exceeded' using errcode='22023';end if;
  v_total:=v_total+v_menu.price_cents::bigint*v_item.quantity;
  insert into cnx_private.mx_lines values(p_org,v_order,p_week,v_item.item_id,v_menu.product_id,v_menu.name,v_item.quantity,v_menu.price_cents);
 end loop;
 if v_total>1000000000 then raise exception 'Order total exceeds limit' using errcode='22023';end if;
 for v_item in select l.product_id,sum(l.quantity)::int as quantity from cnx_private.mx_lines l join public.cnx_cafe_products p on p.organization_id=l.organization_id and p.id=l.product_id and p.stock_tracked where l.organization_id=p_org and l.order_id=v_order group by l.product_id order by l.product_id loop
  update public.cnx_cafe_stock set quantity=quantity-v_item.quantity where organization_id=p_org and product_id=v_item.product_id and quantity>=v_item.quantity returning quantity into v_balance;
  if not found then raise exception 'Insufficient stock' using errcode='22023';end if;
  insert into public.cnx_cafe_stock_movements(organization_id,product_id,order_id,request_id,delta,balance_after,reason,actor) values(p_org,v_item.product_id,v_order,p_request,-v_item.quantity,v_balance,'Marmitex reserved',auth.uid());
 end loop;
 update public.cnx_cafe_orders set total_cents=v_total where organization_id=p_org and id=v_order;
 return v_order;
end $$;

create function cnx_private.mx_action(p_org uuid,p_order uuid,p_request uuid,p_action text,p_amount bigint default null,p_method text default null)
returns text language plpgsql security definer set search_path='' as $$
declare v_order public.cnx_cafe_orders%rowtype;v_event public.cnx_cafe_order_events%rowtype;v_pay public.cnx_cafe_payments%rowtype;v_to text;v_item record;v_balance integer;
begin
 if p_org is null or p_order is null or p_request is null or p_action is null or p_action not in ('pay','cancel','deliver') then raise exception 'Invalid action' using errcode='22023';end if;
 if not cnx_private.cafe_staff_allowed(p_org,case when p_action='deliver' then 'kitchen' else 'cashier' end) then raise exception 'Access denied' using errcode='42501';end if;
 if p_action='pay' then
  if p_amount is null or p_amount<0 or p_method is null or p_method not in ('cash','card','other') then raise exception 'Invalid payment' using errcode='22023';end if;
 elsif p_amount is not null or p_method is not null then raise exception 'Unexpected payment fields' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_org::text,0));
 if not cnx_private.cafe_staff_allowed(p_org,case when p_action='deliver' then 'kitchen' else 'cashier' end) then raise exception 'Access denied' using errcode='42501';end if;
 select * into v_order from public.cnx_cafe_orders where organization_id=p_org and id=p_order and channel='marmitex' for update;
 if not found then raise exception 'Order unavailable' using errcode='22023';end if;
 select * into v_event from public.cnx_cafe_order_events where organization_id=p_org and request_id=p_request;
 if found then
  if v_event.order_id<>p_order or v_event.action<>'mx_'||p_action or v_event.actor<>auth.uid() then raise exception 'Request mismatch' using errcode='22023';end if;
  if p_action='pay' then
   select * into strict v_pay from public.cnx_cafe_payments where organization_id=p_org and order_id=p_order;
   if v_pay.amount_cents<>p_amount or v_pay.method<>p_method then raise exception 'Request mismatch' using errcode='22023';end if;
  end if;
  return v_event.new_status;
 end if;
 if v_order.status<>(case when p_action='deliver' then 'paid' else 'registered' end) then raise exception 'Invalid state' using errcode='22023';end if;
 if p_action='pay' then
  if p_amount<>v_order.total_cents then raise exception 'Payment amount mismatch' using errcode='22023';end if;
  insert into public.cnx_cafe_payments(organization_id,order_id,request_id,amount_cents,method,actor) values(p_org,p_order,p_request,p_amount,p_method,auth.uid());
  v_to:='paid';
 elsif p_action='cancel' then
  for v_item in select item_id,quantity from cnx_private.mx_lines where organization_id=p_org and order_id=p_order order by item_id loop
   update public.cnx_mx_items set reserved_qty=reserved_qty-v_item.quantity where organization_id=p_org and id=v_item.item_id and reserved_qty>=v_item.quantity;
   if not found then raise exception 'Capacity reconciliation required' using errcode='22023';end if;
  end loop;
  for v_item in select product_id,-delta as quantity from public.cnx_cafe_stock_movements where organization_id=p_org and order_id=p_order and reason='Marmitex reserved' order by product_id loop
   update public.cnx_cafe_stock set quantity=quantity+v_item.quantity where organization_id=p_org and product_id=v_item.product_id and quantity+v_item.quantity<=10000000 returning quantity into v_balance;
   if not found then raise exception 'Stock reconciliation required' using errcode='22023';end if;
   insert into public.cnx_cafe_stock_movements(organization_id,product_id,order_id,request_id,delta,balance_after,reason,actor) values(p_org,v_item.product_id,p_order,p_request,v_item.quantity,v_balance,'Marmitex cancelled',auth.uid());
  end loop;
  v_to:='cancelled';
 else v_to:='delivered';end if;
 update public.cnx_cafe_orders set status=v_to where organization_id=p_org and id=p_order;
 insert into public.cnx_cafe_order_events(organization_id,order_id,request_id,action,previous_status,new_status,actor) values(p_org,p_order,p_request,'mx_'||p_action,v_order.status,v_to,auth.uid());
 return v_to;
end $$;
create function cnx_private.mx_queue(p_org uuid,p_week uuid,p_role text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_result jsonb;
begin
 if not cnx_private.cafe_staff_allowed(p_org,p_role) then raise exception 'Access denied' using errcode='42501';end if;
 select coalesce(jsonb_agg(x.payload order by x.created_at,x.id),'[]'::jsonb) into v_result from(
 select o.created_at,o.id,jsonb_build_object('id',o.id,'status',o.status,'customer_name',r.customer_name,'created_at',o.created_at,
 'items',coalesce((select jsonb_agg(jsonb_build_object('name',l.item_name,'quantity',l.quantity) order by l.item_id) from cnx_private.mx_lines l where l.organization_id=p_org and l.order_id=o.id),'[]'::jsonb))
 ||case when p_role='cashier' then jsonb_build_object('total_cents',o.total_cents) else '{}'::jsonb end as payload
 from public.cnx_cafe_orders o join cnx_private.mx_reservations r on r.organization_id=o.organization_id and r.order_id=o.id
 where o.organization_id=p_org and r.week_id=p_week and ((p_role='cashier' and o.status='registered') or (p_role='kitchen' and o.status='paid'))
 order by o.created_at,o.id limit 100) x;
 return v_result;
end $$;

revoke all on function cnx_private.mx_reserve(uuid,uuid,uuid,text,jsonb),cnx_private.mx_action(uuid,uuid,uuid,text,bigint,text),cnx_private.mx_queue(uuid,uuid,text) from public,anon,authenticated;
grant execute on function cnx_private.mx_reserve(uuid,uuid,uuid,text,jsonb),cnx_private.mx_action(uuid,uuid,uuid,text,bigint,text),cnx_private.mx_queue(uuid,uuid,text) to authenticated;
create function public.cnx_mx_reserve(p_org uuid,p_week uuid,p_request uuid,p_name text,p_items jsonb)
returns uuid language sql security invoker set search_path='' as $$ select cnx_private.mx_reserve(p_org,p_week,p_request,p_name,p_items) $$;
create function public.cnx_mx_action(p_org uuid,p_order uuid,p_request uuid,p_action text,p_amount bigint default null,p_method text default null)
returns text language sql security invoker set search_path='' as $$ select cnx_private.mx_action(p_org,p_order,p_request,p_action,p_amount,p_method) $$;
create function public.cnx_mx_queue(p_org uuid,p_week uuid,p_role text)
returns jsonb language sql stable security invoker set search_path='' as $$ select cnx_private.mx_queue(p_org,p_week,p_role) $$;
revoke all on function public.cnx_mx_reserve(uuid,uuid,uuid,text,jsonb),public.cnx_mx_action(uuid,uuid,uuid,text,bigint,text),public.cnx_mx_queue(uuid,uuid,text) from public,anon,authenticated;
grant execute on function public.cnx_mx_reserve(uuid,uuid,uuid,text,jsonb),public.cnx_mx_action(uuid,uuid,uuid,text,bigint,text),public.cnx_mx_queue(uuid,uuid,text) to authenticated;
commit;
