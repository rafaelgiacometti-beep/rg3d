-- Disposable staging only; synthetic import and rollback.
begin;
insert into auth.users(id,aud,role,email,email_confirmed_at) values
 ('d1290000-0000-4000-8000-000000000001','authenticated','authenticated','cafe-history-admin@example.invalid',now()),
 ('d1290000-0000-4000-8000-000000000002','authenticated','authenticated','cafe-history-other@example.invalid',now());
insert into public.cnx_organizations(id,slug,name) values
 ('d1290000-0000-4000-8000-000000000011','rss-import-a','Test A'),
 ('d1290000-0000-4000-8000-000000000012','rss-import-b','Test B');
insert into public.cnx_memberships(organization_id,user_id,role) values
 ('d1290000-0000-4000-8000-000000000011','d1290000-0000-4000-8000-000000000001','admin'),
 ('d1290000-0000-4000-8000-000000000012','d1290000-0000-4000-8000-000000000002','admin');
insert into public.cnx_org_modules(organization_id,module_code,enabled) values
 ('d1290000-0000-4000-8000-000000000011','cafe',true),
 ('d1290000-0000-4000-8000-000000000012','cafe',true);
insert into public.cnx_member_modules(organization_id,user_id,module_code,access_level) values
 ('d1290000-0000-4000-8000-000000000011','d1290000-0000-4000-8000-000000000001','cafe','manage'),
 ('d1290000-0000-4000-8000-000000000012','d1290000-0000-4000-8000-000000000002','cafe','manage');
do $test$
declare a uuid:='d1290000-0000-4000-8000-000000000011'; b uuid:='d1290000-0000-4000-8000-000000000012'; p uuid:='d1290000-0000-4000-8000-000000000021'; u uuid:='d1290000-0000-4000-8000-000000000022'; snap jsonb; result jsonb;
begin
 snap:=jsonb_build_object(
 'products',jsonb_build_array(jsonb_build_object('id',p,'name','Test tracked','category','food','price_cents',150,'active',true,'stock_qty',8),jsonb_build_object('id',u,'name','Test unlimited','category','drink','price_cents',100,'active',true)),
 'orders',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'created_at',now(),'paid_at',now(),'total_cents',500,'status','ready','payment_status','paid','customer_name','TEST','public_token','synthetic'),jsonb_build_object('id',gen_random_uuid(),'created_at',now(),'total_cents',300,'status','cancelled','payment_status','cancelled')),
 'marmitex_orders',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'created_at',now(),'paid_at',now(),'total_cents',1000,'status','delivered','payment_status','paid','customer_phone','synthetic')),
 'cafe_combos',jsonb_build_array(jsonb_build_object('id',gen_random_uuid(),'name','Test combo','price_cents',300,'active',true)),
 'order_items','[]'::jsonb,'cafe_order_lines','[]'::jsonb,'cafe_settings','[]'::jsonb,'cafe_expenses','[]'::jsonb,'cafe_stock_movements','[]'::jsonb,'daily_counters','[]'::jsonb,'marmitex_weeks','[]'::jsonb,'marmitex_items','[]'::jsonb,'marmitex_order_lines','[]'::jsonb,'marmitex_cafe_retiradas','[]'::jsonb,'staff_roles','[]'::jsonb,'stripe_events','[]'::jsonb);
 result:=cnx_private.import_cafe_snapshot(a,'Test cafe',snap);
 if (result->>'paid_cafe_cents')::int<>500 or (result->>'paid_marmitex_cents')::int<>1000 then raise exception 'history totals';end if;
 if (select count(*) from public.cnx_cafe_history_orders where organization_id=a)<>3 then raise exception 'history count';end if;
 if (select quantity from public.cnx_cafe_stock where organization_id=a and product_id=p)<>8 or exists(select 1 from public.cnx_cafe_stock where organization_id=a and product_id=u) then raise exception 'stock snapshot';end if;
 if exists(select 1 from public.cnx_cafe_orders where organization_id=a) or (select orders_open from public.cnx_cafe_settings where organization_id=a) then raise exception 'history reopened';end if;
 if (select count(*) from cnx_private.cafe_import_archive where organization_id=a)<>16 then raise exception 'source archive count';end if;
 if exists(select 1 from cnx_private.cafe_import_archive h cross join lateral jsonb_array_elements(h.rows_json) x where h.organization_id=a and (x?'customer_name' or x?'customer_phone' or x?'public_token')) then raise exception 'sensitive field migrated';end if;
 begin perform cnx_private.import_cafe_snapshot(a,'Repeated',snap);raise exception 'duplicate import';exception when invalid_parameter_value then null;end;
 begin perform cnx_private.import_cafe_snapshot(b,'Malformed',snap-'products');raise exception 'missing source';exception when invalid_parameter_value then null;end;
 if exists(select 1 from public.cnx_cafe_settings where organization_id=b) then raise exception 'partial import';end if;
end $test$;
set local role authenticated;
select set_config('request.jwt.claim.sub','d1290000-0000-4000-8000-000000000001',true);
do $test$ begin
 if (select count(*) from public.cnx_cafe_history_orders)<>3 then raise exception 'own history invisible';end if;
 if has_function_privilege('authenticated','cnx_private.import_cafe_snapshot(uuid,text,jsonb)','execute') or has_table_privilege('authenticated','cnx_private.cafe_import_archive','select') then raise exception 'privileged import exposed';end if;
end $test$;
select set_config('request.jwt.claim.sub','d1290000-0000-4000-8000-000000000002',true);
do $test$ begin
 if exists(select 1 from public.cnx_cafe_history_orders) then raise exception 'other organization history leak';end if;
end $test$;
reset role;
select 'cafe_history_import_passed' as result;
rollback;
