-- STAGING ONLY: controlled legacy snapshot import. Execute after cafe_combos_staging.sql.
-- Run only from a trusted SQL session. Never send real snapshot payloads to GitHub.
begin;
create table cnx_private.cafe_import_runs(
 organization_id uuid primary key references public.cnx_organizations(id) on delete restrict,
 imported_at timestamptz not null default now(),
 source_counts jsonb not null,
 paid_cafe_cents bigint not null,
 paid_marmitex_cents bigint not null
);
create table cnx_private.cafe_import_archive(
 organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
 source_table text not null,
 rows_json jsonb not null check(jsonb_typeof(rows_json)='array'),
 row_count integer not null check(row_count=jsonb_array_length(rows_json)),
 primary key(organization_id,source_table)
);
alter table cnx_private.cafe_import_runs enable row level security;
alter table cnx_private.cafe_import_archive enable row level security;
revoke all on cnx_private.cafe_import_runs,cnx_private.cafe_import_archive from public,anon,authenticated,service_role;
create policy cnx_import_run_deny on cnx_private.cafe_import_runs as restrictive for all to anon,authenticated using(false) with check(false);
create policy cnx_import_archive_deny on cnx_private.cafe_import_archive as restrictive for all to anon,authenticated using(false) with check(false);
create table public.cnx_cafe_history_orders(
 organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
 source text not null check(source in ('cafe','marmitex')),
 legacy_id uuid not null,
 created_at timestamptz not null,
 paid_at timestamptz,
 total_cents bigint not null check(total_cents>=0),
 status text not null,
 payment_status text not null,
 payment_method text,
 primary key(organization_id,source,legacy_id)
);
alter table public.cnx_cafe_history_orders enable row level security;
revoke all on public.cnx_cafe_history_orders from public,anon,authenticated;
grant select on public.cnx_cafe_history_orders to authenticated;
create policy cnx_cafe_history_read on public.cnx_cafe_history_orders for select to authenticated using(cnx_private.can_use_module(organization_id,'cafe','manage'));

-- Snapshot must have exactly the legacy source arrays; import only once into an empty
-- target catalog. Historical orders remain historical and do not adjust stock or ledger.
create function cnx_private.import_cafe_snapshot(p_org uuid,p_display_name text,p_snapshot jsonb)
returns jsonb language plpgsql security invoker set search_path='' as $$
declare sources text[]:=array['products','orders','order_items','cafe_combos','cafe_order_lines','cafe_settings','cafe_expenses','cafe_stock_movements','daily_counters','marmitex_weeks','marmitex_items','marmitex_orders','marmitex_order_lines','marmitex_cafe_retiradas','staff_roles','stripe_events'];
 src text; v_counts jsonb:='{}'; v_paid_cafe bigint; v_paid_mx bigint; v_rows jsonb; n int;
begin
 if p_org is null or p_display_name is null or length(btrim(p_display_name)) not between 2 and 120 or p_snapshot is null or jsonb_typeof(p_snapshot)<>'object' then raise exception 'Invalid snapshot' using errcode='22023';end if;
 if (select count(*) from jsonb_object_keys(p_snapshot))<>array_length(sources,1) then raise exception 'Unexpected snapshot sources' using errcode='22023';end if;
 foreach src in array sources loop
  if jsonb_typeof(p_snapshot->src) is distinct from 'array' or exists(select 1 from jsonb_array_elements(p_snapshot->src) x where jsonb_typeof(x)<>'object') then raise exception 'Invalid source %',src using errcode='22023';end if;
  v_counts:=v_counts||jsonb_build_object(src,jsonb_array_length(p_snapshot->src));
 end loop;
 perform pg_advisory_xact_lock(hashtextextended(p_org::text,0));
 if not exists(select 1 from public.cnx_org_modules where organization_id=p_org and module_code='cafe' and enabled) then raise exception 'Target organization or module invalid' using errcode='22023';end if;
 if exists(select 1 from cnx_private.cafe_import_runs where organization_id=p_org) or exists(select 1 from public.cnx_cafe_products where organization_id=p_org) or exists(select 1 from public.cnx_cafe_combos where organization_id=p_org) or exists(select 1 from public.cnx_cafe_orders where organization_id=p_org) or exists(select 1 from public.cnx_cafe_settings where organization_id=p_org) or exists(select 1 from public.cnx_cafe_history_orders where organization_id=p_org) then raise exception 'Target not empty; reconciliation required' using errcode='22023';end if;
 insert into public.cnx_cafe_settings(organization_id,display_name,orders_open) values(p_org,btrim(p_display_name),false);
 insert into public.cnx_cafe_products(organization_id,id,name,category,price_cents,active,sort_order,stock_tracked,combo_eligible)
 select p_org,id,name,category,price_cents,coalesce(active,false),coalesce(sort_order,0),stock_qty is not null,coalesce(combo_eligible,false)
 from jsonb_to_recordset(p_snapshot->'products') as x(id uuid,name text,category text,price_cents integer,active boolean,sort_order integer,stock_qty integer,combo_eligible boolean);
 get diagnostics n=row_count;if n<>jsonb_array_length(p_snapshot->'products') then raise exception 'Product count mismatch';end if;
 insert into public.cnx_cafe_stock(organization_id,product_id,quantity)
 select p_org,id,stock_qty from jsonb_to_recordset(p_snapshot->'products') as x(id uuid,stock_qty integer) where stock_qty is not null;
 insert into public.cnx_cafe_combos(organization_id,id,name,description,price_cents,active,stock_qty,sort_order)
 select p_org,id,name,coalesce(description,''),price_cents,coalesce(active,false),stock_qty,coalesce(sort_order,0)
 from jsonb_to_recordset(p_snapshot->'cafe_combos') as x(id uuid,name text,description text,price_cents integer,active boolean,stock_qty integer,sort_order integer);
 get diagnostics n=row_count;if n<>jsonb_array_length(p_snapshot->'cafe_combos') then raise exception 'Combo count mismatch';end if;
 insert into public.cnx_cafe_history_orders(organization_id,source,legacy_id,created_at,paid_at,total_cents,status,payment_status,payment_method)
 select p_org,'cafe',id,created_at,paid_at,total_cents,status,payment_status,payment_method
 from jsonb_to_recordset(p_snapshot->'orders') as x(id uuid,created_at timestamptz,paid_at timestamptz,total_cents bigint,status text,payment_status text,payment_method text)
 union all
 select p_org,'marmitex',id,created_at,paid_at,total_cents,status,payment_status,null
 from jsonb_to_recordset(p_snapshot->'marmitex_orders') as x(id uuid,created_at timestamptz,paid_at timestamptz,total_cents bigint,status text,payment_status text);
 get diagnostics n=row_count;if n<>jsonb_array_length(p_snapshot->'orders')+jsonb_array_length(p_snapshot->'marmitex_orders') then raise exception 'Order count mismatch';end if;
 select coalesce(sum(total_cents),0) into v_paid_cafe from public.cnx_cafe_history_orders where organization_id=p_org and source='cafe' and payment_status='paid';
 select coalesce(sum(total_cents),0) into v_paid_mx from public.cnx_cafe_history_orders where organization_id=p_org and source='marmitex' and payment_status='paid';
 -- Preserve legacy references and historical fields privately; remove customer
 -- contacts, active ticket/payment identifiers, and arbitrary free-text notes
 -- from the target archive. The full source snapshot remains in its private vault.
 foreach src in array sources loop
  select coalesce(jsonb_agg(x - array['public_token','customer_name','customer_phone','stripe_session_id','event_id','hash_token','hash_codigo','note','description','responsavel','observacoes']), '[]'::jsonb) into v_rows
  from jsonb_array_elements(p_snapshot->src) x;
  insert into cnx_private.cafe_import_archive values(p_org,src,v_rows,jsonb_array_length(v_rows));
 end loop;
 insert into cnx_private.cafe_import_runs(organization_id,source_counts,paid_cafe_cents,paid_marmitex_cents) values(p_org,v_counts,v_paid_cafe,v_paid_mx);
 return jsonb_build_object('counts',v_counts,'paid_cafe_cents',v_paid_cafe,'paid_marmitex_cents',v_paid_mx,'orders_open',false);
end $$;
revoke all on function cnx_private.import_cafe_snapshot(uuid,text,jsonb) from public,anon,authenticated,service_role;
commit;
