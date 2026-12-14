-- Disposable database only. Synthetic rows, rolled back.
begin;
insert into auth.users(id,aud,role,email,email_confirmed_at) values
 ('d1270000-0000-4000-8000-000000000001','authenticated','authenticated','cafe-ops-manager@example.invalid',now()),
 ('d1270000-0000-4000-8000-000000000002','authenticated','authenticated','cafe-ops-operator@example.invalid',now()),
 ('d1270000-0000-4000-8000-000000000003','authenticated','authenticated','cafe-ops-reader@example.invalid',now());
insert into public.cnx_organizations(id,slug,name) values
 ('d1270000-0000-4000-8000-000000000011','rss-ops-a','Test A'),
 ('d1270000-0000-4000-8000-000000000012','rss-ops-b','Test B');
insert into public.cnx_memberships(organization_id,user_id,role) values
 ('d1270000-0000-4000-8000-000000000011','d1270000-0000-4000-8000-000000000001','admin'),
 ('d1270000-0000-4000-8000-000000000011','d1270000-0000-4000-8000-000000000002','member'),
 ('d1270000-0000-4000-8000-000000000011','d1270000-0000-4000-8000-000000000003','member');
insert into public.cnx_org_modules(organization_id,module_code,enabled) values
 ('d1270000-0000-4000-8000-000000000011','cafe',true),
 ('d1270000-0000-4000-8000-000000000012','cafe',true);
insert into public.cnx_member_modules(organization_id,user_id,module_code,access_level) values
 ('d1270000-0000-4000-8000-000000000011','d1270000-0000-4000-8000-000000000001','cafe','manage'),
 ('d1270000-0000-4000-8000-000000000011','d1270000-0000-4000-8000-000000000002','cafe','edit'),
 ('d1270000-0000-4000-8000-000000000011','d1270000-0000-4000-8000-000000000003','cafe','view');
insert into public.cnx_cafe_products(organization_id,id,name,category,price_cents,active) values
 ('d1270000-0000-4000-8000-000000000011','d1270000-0000-4000-8000-000000000021','Test A','Test',150,true),
 ('d1270000-0000-4000-8000-000000000011','d1270000-0000-4000-8000-000000000023','Test A2','Test',100,true),
 ('d1270000-0000-4000-8000-000000000012','d1270000-0000-4000-8000-000000000022','Test B','Test',200,true);
set local role authenticated;
select set_config('request.jwt.claim.sub','d1270000-0000-4000-8000-000000000001',true);
do $test$
declare a uuid:='d1270000-0000-4000-8000-000000000011'; p uuid:='d1270000-0000-4000-8000-000000000021'; r uuid:=gen_random_uuid();
begin
 if public.cnx_cafe_adjust_stock(a,p,10,'Initial test stock',r)<>10 then raise exception 'stock add';end if;
 if public.cnx_cafe_adjust_stock(a,p,10,'Initial test stock',r)<>10 then raise exception 'stock retry';end if;
 if (select count(*) from public.cnx_cafe_stock_movements where organization_id=a)<>1 then raise exception 'duplicate stock';end if;
 begin perform public.cnx_cafe_adjust_stock(a,p,-11,'Test excess',gen_random_uuid());raise exception 'negative stock';exception when invalid_parameter_value then null;end;
 begin perform public.cnx_cafe_adjust_stock(a,'d1270000-0000-4000-8000-000000000022',1,'Other church',gen_random_uuid());raise exception 'cross tenant product';exception when invalid_parameter_value then null;end;
 begin update public.cnx_cafe_stock set quantity=999 where organization_id=a;raise exception 'direct stock write';exception when insufficient_privilege then null;end;
end $test$;
select set_config('request.jwt.claim.sub','d1270000-0000-4000-8000-000000000002',true);
do $test$
declare a uuid:='d1270000-0000-4000-8000-000000000011'; b uuid:='d1270000-0000-4000-8000-000000000012'; p uuid:='d1270000-0000-4000-8000-000000000021'; p2 uuid:='d1270000-0000-4000-8000-000000000023'; r uuid:=gen_random_uuid(); o uuid; items jsonb;
begin
 items:=jsonb_build_array(jsonb_build_object('product_id',p,'quantity',2,'unit_price_cents',1));
 o:=public.cnx_cafe_register_order(a,r,items);
 if public.cnx_cafe_register_order(a,r,items)<>o then raise exception 'order duplicate';end if;
 if (select total_cents from public.cnx_cafe_orders where organization_id=a and id=o)<>300 then raise exception 'server price';end if;
 if (select quantity from public.cnx_cafe_stock where organization_id=a and product_id=p)<>8 then raise exception 'stock decrement';end if;
 begin perform public.cnx_cafe_register_order(a,r,jsonb_build_array(jsonb_build_object('product_id',p,'quantity',1)));raise exception 'changed retry';exception when invalid_parameter_value then null;end;
 begin perform public.cnx_cafe_register_order(b,gen_random_uuid(),items);raise exception 'cross tenant order';exception when insufficient_privilege then null;end;
 begin perform public.cnx_cafe_adjust_stock(a,p,1,'Forbidden',gen_random_uuid());raise exception 'operator stock admin';exception when insufficient_privilege then null;end;
 begin perform public.cnx_cafe_register_order(a,gen_random_uuid(),jsonb_build_array(jsonb_build_object('product_id',p,'quantity',1),jsonb_build_object('product_id',p2,'quantity',1)));raise exception 'partial stock order';exception when invalid_parameter_value then null;end;
 if (select quantity from public.cnx_cafe_stock where organization_id=a and product_id=p)<>8 or (select count(*) from public.cnx_cafe_orders where organization_id=a)<>1 then raise exception 'partial commit';end if;
end $test$;
select set_config('request.jwt.claim.sub','d1270000-0000-4000-8000-000000000003',true);
do $test$
declare a uuid:='d1270000-0000-4000-8000-000000000011';p uuid:='d1270000-0000-4000-8000-000000000021';
begin
 if exists(select 1 from public.cnx_cafe_orders where organization_id=a) or exists(select 1 from public.cnx_cafe_order_lines where organization_id=a) then raise exception 'reader order leak';end if;
 begin perform public.cnx_cafe_register_order(a,gen_random_uuid(),jsonb_build_array(jsonb_build_object('product_id',p,'quantity',1)));raise exception 'reader writes';exception when insufficient_privilege then null;end;
end $test$;
reset role;
set local role anon;
do $test$ begin
 if has_function_privilege('anon','public.cnx_cafe_register_order(uuid,uuid,jsonb)','execute') or has_table_privilege('anon','public.cnx_cafe_orders','select') then raise exception 'anonymous access';end if;
end $test$;
reset role;
select 'cafe_operations_security_passed' as result;
rollback;
