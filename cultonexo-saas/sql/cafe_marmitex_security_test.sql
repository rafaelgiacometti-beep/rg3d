-- Disposable database only. Synthetic Marmitex and Cafe shared-stock fixture.
begin;
insert into auth.users(id,aud,role,email,email_confirmed_at) values
 ('d1310000-0000-4000-8000-000000000001','authenticated','authenticated','mx-test-manager@example.invalid',now()),
 ('d1310000-0000-4000-8000-000000000002','authenticated','authenticated','mx-test-kitchen@example.invalid',now());
insert into public.cnx_organizations(id,slug,name) values
 ('d1310000-0000-4000-8000-000000000011','rss-mx-a','Test A'),
 ('d1310000-0000-4000-8000-000000000012','rss-mx-b','Test B');
insert into public.cnx_memberships(organization_id,user_id,role) values
 ('d1310000-0000-4000-8000-000000000011','d1310000-0000-4000-8000-000000000001','admin'),
 ('d1310000-0000-4000-8000-000000000011','d1310000-0000-4000-8000-000000000002','member');
insert into public.cnx_org_modules(organization_id,module_code,enabled) values
 ('d1310000-0000-4000-8000-000000000011','cafe',true),('d1310000-0000-4000-8000-000000000012','cafe',true);
insert into public.cnx_member_modules(organization_id,user_id,module_code,access_level) values
 ('d1310000-0000-4000-8000-000000000011','d1310000-0000-4000-8000-000000000001','cafe','manage'),
 ('d1310000-0000-4000-8000-000000000011','d1310000-0000-4000-8000-000000000002','cafe','edit');
insert into public.cnx_cafe_staff_roles values
 ('d1310000-0000-4000-8000-000000000011','d1310000-0000-4000-8000-000000000002','kitchen');
insert into public.cnx_cafe_products(organization_id,id,name,category,price_cents,active,stock_tracked) values
 ('d1310000-0000-4000-8000-000000000011','d1310000-0000-4000-8000-000000000021','Test meal','food',1000,true,true);
insert into public.cnx_mx_weeks(organization_id,id,pickup_date,order_cutoff,orders_open) values
 ('d1310000-0000-4000-8000-000000000011','d1310000-0000-4000-8000-000000000031',current_date+2,now()+interval '1 day',true),
 ('d1310000-0000-4000-8000-000000000011','d1310000-0000-4000-8000-000000000032',current_date+3,now()+interval '1 day',false);
insert into public.cnx_mx_items(organization_id,week_id,id,product_id,name,price_cents,capacity,active) values
 ('d1310000-0000-4000-8000-000000000011','d1310000-0000-4000-8000-000000000031','d1310000-0000-4000-8000-000000000041','d1310000-0000-4000-8000-000000000021','Test meal',1000,3,true);
set local role authenticated;
select set_config('request.jwt.claim.sub','d1310000-0000-4000-8000-000000000001',true);
do $test$
declare a uuid:='d1310000-0000-4000-8000-000000000011';b uuid:='d1310000-0000-4000-8000-000000000012';p uuid:='d1310000-0000-4000-8000-000000000021';w uuid:='d1310000-0000-4000-8000-000000000031';i uuid:='d1310000-0000-4000-8000-000000000041';r uuid:=gen_random_uuid();c uuid:=gen_random_uuid();o uuid;paid uuid;items jsonb;
begin
 perform public.cnx_cafe_adjust_stock(a,p,5,'Initial stock',gen_random_uuid());
 items:=jsonb_build_array(jsonb_build_object('item_id',i,'quantity',2,'price_cents',1));
 o:=public.cnx_mx_reserve(a,w,r,'Test customer',items);
 if public.cnx_mx_reserve(a,w,r,'Test customer',items)<>o then raise exception 'duplicate reservation';end if;
 if (select total_cents from public.cnx_cafe_orders where organization_id=a and id=o)<>2000 then raise exception 'server price';end if;
 if (select quantity from public.cnx_cafe_stock where organization_id=a and product_id=p)<>3 or (select reserved_qty from public.cnx_mx_items where organization_id=a and id=i)<>2 then raise exception 'reservation stock';end if;
 begin perform public.cnx_mx_reserve(a,w,r,'Changed',items);raise exception 'changed retry';exception when invalid_parameter_value then null;end;
 begin perform public.cnx_mx_reserve(b,w,gen_random_uuid(),'Test customer',items);raise exception 'cross organization reserve';exception when insufficient_privilege then null;end;
 begin perform public.cnx_mx_reserve(a,'d1310000-0000-4000-8000-000000000032',gen_random_uuid(),'Test customer',items);raise exception 'closed week';exception when invalid_parameter_value then null;end;
 begin perform public.cnx_mx_reserve(a,w,gen_random_uuid(),'Test customer',items);raise exception 'capacity exceeded';exception when invalid_parameter_value then null;end;
 if jsonb_array_length(public.cnx_cafe_queue(a,'cashier'))<>0 or jsonb_array_length(public.cnx_mx_queue(a,w,'cashier'))<>1 then raise exception 'queue separation';end if;
 begin perform public.cnx_cafe_transition(a,o,gen_random_uuid(),'pay',2000,'cash');raise exception 'cafe bypass';exception when invalid_parameter_value then null;end;
 if public.cnx_mx_action(a,o,c,'cancel')<>'cancelled' then raise exception 'cancel';end if;
 if public.cnx_mx_action(a,o,c,'cancel')<>'cancelled' then raise exception 'cancel retry';end if;
 if (select quantity from public.cnx_cafe_stock where organization_id=a and product_id=p)<>5 or (select reserved_qty from public.cnx_mx_items where organization_id=a and id=i)<>0 then raise exception 'cancel restore';end if;
 paid:=public.cnx_mx_reserve(a,w,gen_random_uuid(),'Test customer',items);
 perform public.cnx_cafe_register_order(a,gen_random_uuid(),jsonb_build_array(jsonb_build_object('product_id',p,'quantity',3)));
 if (select quantity from public.cnx_cafe_stock where organization_id=a and product_id=p)<>0 then raise exception 'shared stock';end if;
 begin perform public.cnx_mx_reserve(a,w,gen_random_uuid(),'Test customer',jsonb_build_array(jsonb_build_object('item_id',i,'quantity',1)));raise exception 'negative stock';exception when invalid_parameter_value then null;end;
 if (select reserved_qty from public.cnx_mx_items where organization_id=a and id=i)<>2 then raise exception 'partial reservation';end if;
 if public.cnx_mx_action(a,paid,gen_random_uuid(),'pay',2000,'cash')<>'paid' then raise exception 'payment';end if;
 begin perform public.cnx_mx_action(a,paid,gen_random_uuid(),'cancel');raise exception 'paid cancel';exception when invalid_parameter_value then null;end;
 perform set_config('rss_test.mx_order',paid::text,true);
end $test$;
select set_config('request.jwt.claim.sub','d1310000-0000-4000-8000-000000000002',true);
do $test$
declare a uuid:='d1310000-0000-4000-8000-000000000011';w uuid:='d1310000-0000-4000-8000-000000000031';o uuid:=current_setting('rss_test.mx_order')::uuid;q jsonb;
begin
 q:=public.cnx_mx_queue(a,w,'kitchen');
 if jsonb_array_length(q)<>1 or q->0?'total_cents' then raise exception 'pickup privacy';end if;
 begin perform public.cnx_mx_action(a,o,gen_random_uuid(),'pay',2000,'cash');raise exception 'kitchen payment';exception when insufficient_privilege then null;end;
 if public.cnx_mx_action(a,o,gen_random_uuid(),'deliver')<>'delivered' then raise exception 'pickup';end if;
 if jsonb_array_length(public.cnx_mx_queue(a,w,'kitchen'))<>0 then raise exception 'delivered queued';end if;
end $test$;
reset role;
select 'cafe_marmitex_security_passed' as result;
rollback;
