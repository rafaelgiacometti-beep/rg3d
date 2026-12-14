-- STAGING ONLY. Public QR intake: bounded pending requests, no charge or stock
-- reservation until accepted by authorized cashier. Requires a separate gateway
-- with CAPTCHA and IP limits; no anonymous database execution is granted.
begin;
create table cnx_private.cafe_qr_keys(
 organization_id uuid primary key references public.cnx_organizations(id) on delete restrict,
 token_hash bytea not null unique,
 expires_at timestamptz not null,
 created_by uuid not null references auth.users(id)
);
create table cnx_private.cafe_qr_requests(
 organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
 id uuid not null default gen_random_uuid(),
 request_id uuid not null,
 token_hash bytea not null,
 channel text not null check(channel in ('cafe','marmitex')),
 week_id uuid,
 customer_name text not null check(length(customer_name) between 2 and 100),
 items jsonb not null check(jsonb_typeof(items)='array'),
 status text not null default 'pending' check(status in ('pending','accepted','rejected')),
 order_id uuid,
 created_at timestamptz not null default now(),
 resolved_at timestamptz,
 resolved_by uuid references auth.users(id),
 primary key(organization_id,id), unique(organization_id,request_id),
 foreign key(organization_id,order_id) references public.cnx_cafe_orders(organization_id,id) on delete restrict,
 foreign key(organization_id,week_id) references public.cnx_mx_weeks(organization_id,id) on delete restrict
);
create index cafe_qr_requests_recent on cnx_private.cafe_qr_requests(organization_id,created_at desc);
alter table cnx_private.cafe_qr_keys enable row level security;
alter table cnx_private.cafe_qr_requests enable row level security;
revoke all on cnx_private.cafe_qr_keys,cnx_private.cafe_qr_requests from public,anon,authenticated,service_role;
create policy cnx_qr_keys_deny on cnx_private.cafe_qr_keys as restrictive for all to anon,authenticated using(false) with check(false);
create policy cnx_qr_requests_deny on cnx_private.cafe_qr_requests as restrictive for all to anon,authenticated using(false) with check(false);
grant usage on schema cnx_private to service_role;
-- A QR is deliberately short-lived and rotation immediately invalidates the old link.
create function cnx_private.cafe_qr_rotate(p_org uuid,p_open boolean)
returns text language plpgsql security definer set search_path='' as $$
declare t text;
begin
 if auth.uid() is null or not cnx_private.can_use_module(p_org,'cafe','manage') then raise exception 'Access denied' using errcode='42501';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_org::text,0));
 if not cnx_private.can_use_module(p_org,'cafe','manage') then raise exception 'Access denied' using errcode='42501';end if;
 if not coalesce(p_open,false) then
  delete from cnx_private.cafe_qr_keys where organization_id=p_org;
  return null;
 end if;
 if not exists(select 1 from public.cnx_cafe_settings where organization_id=p_org) then raise exception 'Configure cafe first' using errcode='22023';end if;
 t:=replace(gen_random_uuid()::text,'-','')||replace(gen_random_uuid()::text,'-','');
 insert into cnx_private.cafe_qr_keys values(p_org,sha256(convert_to(t,'UTF8')),now()+interval '12 hours',auth.uid())
 on conflict(organization_id) do update set token_hash=excluded.token_hash,expires_at=excluded.expires_at,created_by=excluded.created_by;
 return t;
end $$;
create function public.cnx_cafe_qr_rotate(p_org uuid,p_open boolean)
returns text language sql security invoker set search_path='' as $$ select cnx_private.cafe_qr_rotate(p_org,p_open) $$;
-- Shared gate: valid capability, active organization and unexpired module.
create function cnx_private.cafe_qr_org(p_token text)
returns uuid language plpgsql stable security definer set search_path='' as $$
declare o uuid;
begin
 if p_token is null or p_token !~ '^[a-f0-9]{64}$' then raise exception 'Menu unavailable' using errcode='22023';end if;
 select k.organization_id into o from cnx_private.cafe_qr_keys k
 join public.cnx_organizations n on n.id=k.organization_id
 join public.cnx_org_modules m on m.organization_id=n.id and m.module_code='cafe'
 where k.token_hash=sha256(convert_to(p_token,'UTF8')) and k.expires_at>now() and n.status<>'suspended' and m.enabled and (m.pilot_until is null or m.pilot_until>now());
 if o is null then raise exception 'Menu unavailable' using errcode='22023';end if;
 return o;
end $$;
create function cnx_private.cafe_qr_menu(p_token text)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare o uuid:=cnx_private.cafe_qr_org(p_token); r jsonb;
begin
 select jsonb_build_object('name',s.display_name,
 'products',coalesce((select jsonb_agg(jsonb_build_object('id',p.id,'name',p.name,'category',p.category,'price_cents',p.price_cents,'combo_eligible',p.combo_eligible) order by p.sort_order,p.name) from public.cnx_cafe_products p where p.organization_id=o and p.active),'[]'::jsonb),
 'combos',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'name',c.name,'price_cents',c.price_cents) order by c.sort_order,c.name) from public.cnx_cafe_combos c where c.organization_id=o and c.active and (c.stock_qty is null or c.stock_qty>0)),'[]'::jsonb),
 'weeks',coalesce((select jsonb_agg(jsonb_build_object('id',w.id,'pickup_date',w.pickup_date,'pickup_note',w.pickup_note,'items',coalesce((select jsonb_agg(jsonb_build_object('id',i.id,'name',i.name,'price_cents',i.price_cents) order by i.name) from public.cnx_mx_items i join public.cnx_cafe_products p on p.organization_id=i.organization_id and p.id=i.product_id where i.organization_id=o and i.week_id=w.id and i.active and p.active and (i.capacity is null or i.reserved_qty<i.capacity)),'[]'::jsonb)) order by w.pickup_date) from public.cnx_mx_weeks w where w.organization_id=o and w.orders_open and w.order_cutoff>now() and w.pickup_date>=(now() at time zone 'Europe/Lisbon')::date),'[]'::jsonb))
 into r from public.cnx_cafe_settings s where s.organization_id=o;
 if r is null then raise exception 'Menu unavailable' using errcode='22023';end if;
 return r;
end $$;
create function public.cnx_cafe_qr_menu(p_token text)
returns jsonb language sql stable security invoker set search_path='' as $$ select cnx_private.cafe_qr_menu(p_token) $$;

create function cnx_private.cafe_qr_submit(p_token text,p_request uuid,p_channel text,p_week uuid,p_name text,p_items jsonb)
returns uuid language plpgsql security definer set search_path='' as $$
declare o uuid:=cnx_private.cafe_qr_org(p_token); old cnx_private.cafe_qr_requests%rowtype; r uuid; normalized jsonb; x jsonb; k text; id1 uuid; id2 uuid; id3 uuid; q int; menu jsonb;
begin
 if p_request is null or p_channel is null or p_channel not in ('cafe','marmitex') or p_name is null or length(btrim(p_name)) not between 2 and 100 or p_items is null or jsonb_typeof(p_items)<>'array' then raise exception 'Invalid request' using errcode='22023';end if;
 if jsonb_array_length(p_items) not between 1 and 20 or octet_length(p_items::text)>16000 or (p_channel='cafe' and p_week is not null) or (p_channel='marmitex' and p_week is null) then raise exception 'Invalid request' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(o::text,0));
 if cnx_private.cafe_qr_org(p_token)<>o then raise exception 'Menu unavailable' using errcode='22023';end if;
 normalized:='[]'::jsonb;
 for x in select value from jsonb_array_elements(p_items) loop
  if jsonb_typeof(x)<>'object' or jsonb_typeof(x->'quantity') is distinct from 'number' or (x->>'quantity') !~ '^[0-9]{1,2}$' then raise exception 'Invalid quantity' using errcode='22023';end if;
  q:=(x->>'quantity')::int;
  if q not between 1 and 20 then raise exception 'Invalid quantity' using errcode='22023';end if;
  k:=case when p_channel='marmitex' then 'mx' else coalesce(x->>'kind','unit') end;
  begin
   if k='mx' then
    id1:=(x->>'item_id')::uuid;
    if id1 is null then raise invalid_parameter_value;end if;
    normalized:=normalized||jsonb_build_array(jsonb_build_object('item_id',id1,'quantity',q));
   elsif k='unit' then
    id1:=(x->>'product_id')::uuid;
    if id1 is null then raise invalid_parameter_value;end if;
    normalized:=normalized||jsonb_build_array(jsonb_build_object('kind','unit','product_id',id1,'quantity',q));
   elsif k='combo' then
    id1:=(x->>'combo_id')::uuid;id2:=(x->>'food_id')::uuid;id3:=(x->>'drink_id')::uuid;
    if id1 is null or id2 is null or id3 is null then raise invalid_parameter_value;end if;
    normalized:=normalized||jsonb_build_array(jsonb_build_object('kind','combo','combo_id',id1,'food_id',id2,'drink_id',id3,'quantity',q));
   else raise invalid_parameter_value;end if;
  exception when invalid_text_representation or invalid_parameter_value then raise exception 'Invalid item' using errcode='22023';end;
 end loop;
 select jsonb_agg(value order by value::text) into normalized from jsonb_array_elements(normalized);
 if exists(select 1 from jsonb_array_elements(normalized) z group by z-'quantity' having count(*)>1) then raise exception 'Duplicate item' using errcode='22023';end if;
 select * into old from cnx_private.cafe_qr_requests where organization_id=o and request_id=p_request;
 if found then
  if old.token_hash<>sha256(convert_to(p_token,'UTF8')) or old.channel<>p_channel or old.week_id is distinct from p_week or old.customer_name<>btrim(p_name) or old.items<>normalized then raise exception 'Request mismatch' using errcode='22023';end if;
  return old.id;
 end if;
 if (select count(*) from cnx_private.cafe_qr_requests where organization_id=o and created_at>now()-interval '1 minute')>=30 or (select count(*) from cnx_private.cafe_qr_requests where organization_id=o and status='pending')>=100 then raise exception 'Queue full' using errcode='22023';end if;
 -- Validate against the same tenant's currently visible catalogue before storing.
 for x in select value from jsonb_array_elements(normalized) loop
  if p_channel='marmitex' then
   if not exists(select 1 from public.cnx_mx_items i join public.cnx_mx_weeks w on w.organization_id=i.organization_id and w.id=i.week_id join public.cnx_cafe_products p on p.organization_id=i.organization_id and p.id=i.product_id where i.organization_id=o and i.id=(x->>'item_id')::uuid and i.week_id=p_week and i.active and p.active and w.orders_open and w.order_cutoff>now() and w.pickup_date>=(now() at time zone 'Europe/Lisbon')::date and (i.capacity is null or i.reserved_qty+(x->>'quantity')::int<=i.capacity)) then raise exception 'Item unavailable' using errcode='22023';end if;
  elsif x->>'kind'='unit' then
   if not exists(select 1 from public.cnx_cafe_products where organization_id=o and id=(x->>'product_id')::uuid and active and price_cents is not null) then raise exception 'Item unavailable' using errcode='22023';end if;
  else
   if not exists(select 1 from public.cnx_cafe_combos where organization_id=o and id=(x->>'combo_id')::uuid and active and (stock_qty is null or stock_qty>0)) or not exists(select 1 from public.cnx_cafe_products where organization_id=o and id=(x->>'food_id')::uuid and active and category='food' and combo_eligible) or not exists(select 1 from public.cnx_cafe_products where organization_id=o and id=(x->>'drink_id')::uuid and active and category='drink' and combo_eligible) then raise exception 'Item unavailable' using errcode='22023';end if;
  end if;
 end loop;
 insert into cnx_private.cafe_qr_requests(organization_id,request_id,token_hash,channel,week_id,customer_name,items) values(o,p_request,sha256(convert_to(p_token,'UTF8')),p_channel,p_week,btrim(p_name),normalized) returning id into r;
 return r;
end $$;
create function public.cnx_cafe_qr_submit(p_token text,p_request uuid,p_channel text,p_week uuid,p_name text,p_items jsonb)
returns uuid language sql security invoker set search_path='' as $$ select cnx_private.cafe_qr_submit(p_token,p_request,p_channel,p_week,p_name,p_items) $$;

create function cnx_private.cafe_qr_queue(p_org uuid)
returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not cnx_private.cafe_staff_allowed(p_org,'cashier') then raise exception 'Access denied' using errcode='42501';end if;
 return coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at) from (select id,channel,week_id,customer_name,items,created_at from cnx_private.cafe_qr_requests where organization_id=p_org and status='pending' order by created_at limit 100) x),'[]'::jsonb);
end $$;
create function public.cnx_cafe_qr_queue(p_org uuid)
returns jsonb language sql stable security invoker set search_path='' as $$ select cnx_private.cafe_qr_queue(p_org) $$;
create function cnx_private.cafe_qr_resolve(p_org uuid,p_id uuid,p_accept boolean)
returns text language plpgsql security definer set search_path='' as $$
declare r cnx_private.cafe_qr_requests%rowtype; oid uuid; target text;
begin
 if not cnx_private.cafe_staff_allowed(p_org,'cashier') then raise exception 'Access denied' using errcode='42501';end if;
 if p_accept is null then raise exception 'Invalid decision' using errcode='22023';end if;
 perform pg_advisory_xact_lock(hashtextextended(p_org::text,0));
 if not cnx_private.cafe_staff_allowed(p_org,'cashier') then raise exception 'Access denied' using errcode='42501';end if;
 select * into r from cnx_private.cafe_qr_requests where organization_id=p_org and id=p_id for update;
 if not found then raise exception 'Request unavailable' using errcode='22023';end if;
 target:=case when p_accept then 'accepted' else 'rejected' end;
 if r.status=target then return target;end if;
 if r.status<>'pending' then raise exception 'Already resolved' using errcode='22023';end if;
 if p_accept then
  if r.channel='cafe' then oid:=cnx_private.cafe_register_order(p_org,r.id,r.items);
  else oid:=cnx_private.mx_reserve(p_org,r.week_id,r.id,r.customer_name,r.items);end if;
 end if;
 update cnx_private.cafe_qr_requests set status=target,order_id=oid,resolved_at=now(),resolved_by=auth.uid() where organization_id=p_org and id=p_id;
 return target;
end $$;
create function public.cnx_cafe_qr_resolve(p_org uuid,p_id uuid,p_accept boolean)
returns text language sql security invoker set search_path='' as $$ select cnx_private.cafe_qr_resolve(p_org,p_id,p_accept) $$;
revoke all on function cnx_private.cafe_qr_org(text),cnx_private.cafe_qr_rotate(uuid,boolean),cnx_private.cafe_qr_menu(text),cnx_private.cafe_qr_submit(text,uuid,text,uuid,text,jsonb),cnx_private.cafe_qr_queue(uuid),cnx_private.cafe_qr_resolve(uuid,uuid,boolean),public.cnx_cafe_qr_rotate(uuid,boolean),public.cnx_cafe_qr_menu(text),public.cnx_cafe_qr_submit(text,uuid,text,uuid,text,jsonb),public.cnx_cafe_qr_queue(uuid),public.cnx_cafe_qr_resolve(uuid,uuid,boolean) from public,anon,authenticated,service_role;
grant execute on function cnx_private.cafe_qr_rotate(uuid,boolean),cnx_private.cafe_qr_queue(uuid),cnx_private.cafe_qr_resolve(uuid,uuid,boolean),public.cnx_cafe_qr_rotate(uuid,boolean),public.cnx_cafe_qr_queue(uuid),public.cnx_cafe_qr_resolve(uuid,uuid,boolean) to authenticated;
grant execute on function cnx_private.cafe_qr_menu(text),cnx_private.cafe_qr_submit(text,uuid,text,uuid,text,jsonb),public.cnx_cafe_qr_menu(text),public.cnx_cafe_qr_submit(text,uuid,text,uuid,text,jsonb) to service_role;
commit;
