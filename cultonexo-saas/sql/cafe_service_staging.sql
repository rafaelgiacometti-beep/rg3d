-- STAGING ONLY: role-separated cashier and kitchen workflow.
-- Depends on cafe_history_import_staging.sql. Payments are records of amounts
-- already received externally, never a gateway charge or accounting posting.
begin;
alter table public.cnx_cafe_orders drop constraint cnx_cafe_orders_status_check;
alter table public.cnx_cafe_orders add constraint cnx_cafe_orders_status_check
 check(status in ('registered','paid','preparing','ready','delivered'));
create table public.cnx_cafe_staff_roles(
 organization_id uuid not null,
 user_id uuid not null,
 role text not null check(role in ('cashier','kitchen')),
 primary key(organization_id,user_id,role),
 foreign key(organization_id,user_id) references public.cnx_memberships(organization_id,user_id) on delete cascade
);
alter table public.cnx_cafe_staff_roles enable row level security;
revoke all on public.cnx_cafe_staff_roles from public,anon,authenticated;
grant select,insert,delete on public.cnx_cafe_staff_roles to authenticated;
create policy cnx_cafe_roles_read on public.cnx_cafe_staff_roles for select to authenticated
 using(cnx_private.can_use_module(organization_id,'cafe','manage') or (user_id=(select auth.uid()) and cnx_private.can_use_module(organization_id,'cafe','edit')));
create policy cnx_cafe_roles_insert on public.cnx_cafe_staff_roles for insert to authenticated
 with check(cnx_private.can_use_module(organization_id,'cafe','manage'));
create policy cnx_cafe_roles_delete on public.cnx_cafe_staff_roles for delete to authenticated
 using(cnx_private.can_use_module(organization_id,'cafe','manage'));

create function cnx_private.cafe_staff_allowed(p_org uuid,p_role text)
returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and p_role in ('cashier','kitchen') and
  (cnx_private.can_use_module(p_org,'cafe','manage') or
   (cnx_private.can_use_module(p_org,'cafe','edit') and exists(
    select 1 from public.cnx_cafe_staff_roles r where r.organization_id=p_org and r.user_id=auth.uid() and r.role=p_role)))
$$;
revoke all on function cnx_private.cafe_staff_allowed(uuid,text) from public,anon,authenticated;
grant execute on function cnx_private.cafe_staff_allowed(uuid,text) to authenticated;

create table public.cnx_cafe_payments(
 organization_id uuid not null,order_id uuid not null,request_id uuid not null,
 amount_cents bigint not null check(amount_cents between 0 and 1000000000),
 method text not null check(method in ('cash','card','other')),
 actor uuid not null references auth.users(id),
 created_at timestamptz not null default now(),
 primary key(organization_id,order_id),unique(organization_id,request_id),
 foreign key(organization_id,order_id) references public.cnx_cafe_orders(organization_id,id) on delete restrict
);
create table public.cnx_cafe_order_events(
 organization_id uuid not null,order_id uuid not null,request_id uuid not null,
 action text not null check(action in ('pay','start','ready','deliver')),
 previous_status text not null,new_status text not null,
 actor uuid not null references auth.users(id),created_at timestamptz not null default now(),
 primary key(organization_id,request_id),
 foreign key(organization_id,order_id) references public.cnx_cafe_orders(organization_id,id) on delete restrict
);
alter table public.cnx_cafe_payments enable row level security;
alter table public.cnx_cafe_order_events enable row level security;
revoke all on public.cnx_cafe_payments,public.cnx_cafe_order_events from public,anon,authenticated;
grant select on public.cnx_cafe_payments,public.cnx_cafe_order_events to authenticated;
create policy cnx_cafe_payment_read on public.cnx_cafe_payments for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','manage'));
create policy cnx_cafe_event_read on public.cnx_cafe_order_events for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','manage'));

-- Existing order core is no longer directly callable by application roles.
alter function cnx_private.cafe_register_order(uuid,uuid,jsonb) rename to cafe_register_order_internal;
revoke all on function cnx_private.cafe_register_order_internal(uuid,uuid,jsonb) from public,anon,authenticated;
create function cnx_private.cafe_register_order(p_org uuid,p_request uuid,p_items jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
begin
 if not cnx_private.cafe_staff_allowed(p_org,'cashier') then raise exception 'Access denied' using errcode='42501';end if;
 return cnx_private.cafe_register_order_internal(p_org,p_request,p_items);
end $$;
revoke all on function cnx_private.cafe_register_order(uuid,uuid,jsonb) from public,anon,authenticated;
grant execute on function cnx_private.cafe_register_order(uuid,uuid,jsonb) to authenticated;
create or replace function public.cnx_cafe_register_order(p_org uuid,p_request uuid,p_items jsonb)
returns uuid language sql security invoker set search_path='' as $$ select cnx_private.cafe_register_order(p_org,p_request,p_items) $$;

create function cnx_private.cafe_transition(p_org uuid,p_order uuid,p_request uuid,p_action text,p_amount bigint default null,p_method text default null)
returns text language plpgsql security definer set search_path='' as $$
declare v_role text; v_from text;v_to text;v_order public.cnx_cafe_orders%rowtype;
 v_event public.cnx_cafe_order_events%rowtype;v_pay public.cnx_cafe_payments%rowtype;
begin
 if p_org is null or p_order is null or p_request is null or p_action is null or p_action not in ('pay','start','ready','deliver') then raise exception 'Invalid transition' using errcode='22023';end if;
 v_role:=case when p_action='pay' then 'cashier' else 'kitchen' end;
 if not cnx_private.cafe_staff_allowed(p_org,v_role) then raise exception 'Access denied' using errcode='42501';end if;
 if p_action='pay' then
  if p_amount is null or p_amount<0 or p_method is null or p_method not in ('cash','card','other') then raise exception 'Invalid payment' using errcode='22023';end if;
 elsif p_amount is not null or p_method is not null then raise exception 'Unexpected payment fields' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_org::text,0));
 if not cnx_private.cafe_staff_allowed(p_org,v_role) then raise exception 'Access denied' using errcode='42501';end if;
 select * into v_order from public.cnx_cafe_orders where organization_id=p_org and id=p_order for update;
 if not found then raise exception 'Order unavailable' using errcode='22023';end if;
 select * into v_event from public.cnx_cafe_order_events where organization_id=p_org and request_id=p_request;
 if found then
  if v_event.order_id<>p_order or v_event.action<>p_action or v_event.actor<>auth.uid() then raise exception 'Request mismatch' using errcode='22023';end if;
  if p_action='pay' then
   select * into strict v_pay from public.cnx_cafe_payments where organization_id=p_org and order_id=p_order;
   if v_pay.amount_cents<>p_amount or v_pay.method<>p_method then raise exception 'Request mismatch' using errcode='22023';end if;
  end if;
  return v_event.new_status;
 end if;
 v_from:=case p_action when 'pay' then 'registered' when 'start' then 'paid' when 'ready' then 'preparing' when 'deliver' then 'ready' end;
 v_to:=case p_action when 'pay' then 'paid' when 'start' then 'preparing' when 'ready' then 'ready' when 'deliver' then 'delivered' end;
 if v_order.status<>v_from then raise exception 'Invalid order state' using errcode='22023';end if;
 if p_action='pay' then
  if p_amount<>v_order.total_cents then raise exception 'Payment amount mismatch' using errcode='22023';end if;
  insert into public.cnx_cafe_payments(organization_id,order_id,request_id,amount_cents,method,actor) values(p_org,p_order,p_request,p_amount,p_method,auth.uid());
 end if;
 update public.cnx_cafe_orders set status=v_to where organization_id=p_org and id=p_order;
 insert into public.cnx_cafe_order_events(organization_id,order_id,request_id,action,previous_status,new_status,actor) values(p_org,p_order,p_request,p_action,v_from,v_to,auth.uid());
 return v_to;
end $$;
revoke all on function cnx_private.cafe_transition(uuid,uuid,uuid,text,bigint,text) from public,anon,authenticated;
grant execute on function cnx_private.cafe_transition(uuid,uuid,uuid,text,bigint,text) to authenticated;
create function public.cnx_cafe_transition(p_org uuid,p_order uuid,p_request uuid,p_action text,p_amount bigint default null,p_method text default null)
returns text language sql security invoker set search_path='' as $$ select cnx_private.cafe_transition(p_org,p_order,p_request,p_action,p_amount,p_method) $$;
revoke all on function public.cnx_cafe_transition(uuid,uuid,uuid,text,bigint,text) from public,anon,authenticated;
grant execute on function public.cnx_cafe_transition(uuid,uuid,uuid,text,bigint,text) to authenticated;

-- Kitchen gets only paid operational orders and item descriptions, never financial amounts.
create function cnx_private.cafe_queue(p_org uuid,p_role text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_result jsonb;
begin
 if not cnx_private.cafe_staff_allowed(p_org,p_role) then raise exception 'Access denied' using errcode='42501';end if;
 select coalesce(jsonb_agg(x.payload order by x.created_at,x.id),'[]'::jsonb) into v_result from (
 select o.created_at,o.id,
  jsonb_build_object('id',o.id,'created_at',o.created_at,'status',o.status,
   'items',coalesce((select jsonb_agg(z.item order by z.item::text) from (
    select jsonb_build_object('name',l.name_snapshot,'quantity',l.quantity) as item from public.cnx_cafe_order_lines l where l.organization_id=p_org and l.order_id=o.id
    union all
    select jsonb_build_object('name',l.combo_name||' — '||l.food_name||' + '||l.drink_name,'quantity',l.quantity) from public.cnx_cafe_order_combo_lines l where l.organization_id=p_org and l.order_id=o.id
   ) z),'[]'::jsonb))
   ||case when p_role='cashier' then jsonb_build_object('total_cents',o.total_cents) else '{}'::jsonb end as payload
 from public.cnx_cafe_orders o where o.organization_id=p_org
 and ((p_role='cashier' and o.status='registered') or (p_role='kitchen' and o.status in ('paid','preparing','ready')))
 order by o.created_at,o.id limit 100) x;
 return v_result;
end $$;
revoke all on function cnx_private.cafe_queue(uuid,text) from public,anon,authenticated;
grant execute on function cnx_private.cafe_queue(uuid,text) to authenticated;
create function public.cnx_cafe_queue(p_org uuid,p_role text)
returns jsonb language sql stable security invoker set search_path='' as $$ select cnx_private.cafe_queue(p_org,p_role) $$;
revoke all on function public.cnx_cafe_queue(uuid,text) from public,anon,authenticated;
grant execute on function public.cnx_cafe_queue(uuid,text) to authenticated;
commit;
