-- Disposable database only. Synthetic cashier, kitchen and manager fixtures.
begin;
insert into auth.users(id,aud,role,email,email_confirmed_at) values
 ('d1300000-0000-4000-8000-000000000001','authenticated','authenticated','cafe-service-manager@example.invalid',now()),
 ('d1300000-0000-4000-8000-000000000002','authenticated','authenticated','cafe-service-cashier@example.invalid',now()),
 ('d1300000-0000-4000-8000-000000000003','authenticated','authenticated','cafe-service-kitchen@example.invalid',now());
insert into public.cnx_organizations(id,slug,name) values
 ('d1300000-0000-4000-8000-000000000011','rss-service-a','Test A'),
 ('d1300000-0000-4000-8000-000000000012','rss-service-b','Test B');
insert into public.cnx_memberships(organization_id,user_id,role) values
 ('d1300000-0000-4000-8000-000000000011','d1300000-0000-4000-8000-000000000001','admin'),
 ('d1300000-0000-4000-8000-000000000011','d1300000-0000-4000-8000-000000000002','member'),
 ('d1300000-0000-4000-8000-000000000011','d1300000-0000-4000-8000-000000000003','member');
insert into public.cnx_org_modules(organization_id,module_code,enabled) values
 ('d1300000-0000-4000-8000-000000000011','cafe',true),('d1300000-0000-4000-8000-000000000012','cafe',true);
insert into public.cnx_member_modules(organization_id,user_id,module_code,access_level) values
 ('d1300000-0000-4000-8000-000000000011','d1300000-0000-4000-8000-000000000001','cafe','manage'),
 ('d1300000-0000-4000-8000-000000000011','d1300000-0000-4000-8000-000000000002','cafe','edit'),
 ('d1300000-0000-4000-8000-000000000011','d1300000-0000-4000-8000-000000000003','cafe','edit');
insert into public.cnx_cafe_products(organization_id,id,name,category,price_cents,active,stock_tracked) values
 ('d1300000-0000-4000-8000-000000000011','d1300000-0000-4000-8000-000000000021','Test product','food',250,true,false);
set local role authenticated;
select set_config('request.jwt.claim.sub','d1300000-0000-4000-8000-000000000001',true);
insert into public.cnx_cafe_staff_roles values
 ('d1300000-0000-4000-8000-000000000011','d1300000-0000-4000-8000-000000000002','cashier'),
 ('d1300000-0000-4000-8000-000000000011','d1300000-0000-4000-8000-000000000003','kitchen');
select set_config('request.jwt.claim.sub','d1300000-0000-4000-8000-000000000002',true);
do $test$
declare a uuid:='d1300000-0000-4000-8000-000000000011';b uuid:='d1300000-0000-4000-8000-000000000012';o uuid;p uuid:='d1300000-0000-4000-8000-000000000021'; req uuid:=gen_random_uuid(); q jsonb;
begin
 o:=public.cnx_cafe_register_order(a,gen_random_uuid(),jsonb_build_array(jsonb_build_object('product_id',p,'quantity',2)));
 perform set_config('rss_test.order',o::text,true);
 q:=public.cnx_cafe_queue(a,'cashier');
 if jsonb_array_length(q)<>1 or (q->0->>'total_cents')::int<>500 then raise exception 'cashier queue';end if;
 begin perform public.cnx_cafe_queue(b,'cashier');raise exception 'cross organization queue';exception when insufficient_privilege then null;end;
 begin perform public.cnx_cafe_queue(a,'kitchen');raise exception 'cashier kitchen access';exception when insufficient_privilege then null;end;
 begin insert into public.cnx_cafe_staff_roles values(a,auth.uid(),'kitchen');raise exception 'role escalation';exception when insufficient_privilege then null;end;
 begin perform public.cnx_cafe_transition(a,o,req,'pay',499,'cash');raise exception 'wrong payment amount';exception when invalid_parameter_value then null;end;
 if public.cnx_cafe_transition(a,o,req,'pay',500,'cash')<>'paid' then raise exception 'pay';end if;
 if public.cnx_cafe_transition(a,o,req,'pay',500,'cash')<>'paid' then raise exception 'retry';end if;
 begin perform public.cnx_cafe_transition(a,o,req,'pay',500,'card');raise exception 'changed retry';exception when invalid_parameter_value then null;end;
 begin perform public.cnx_cafe_transition(a,o,gen_random_uuid(),'pay',500,'cash');raise exception 'duplicate payment';exception when invalid_parameter_value then null;end;
 if jsonb_array_length(public.cnx_cafe_queue(a,'cashier'))<>0 then raise exception 'paid still in cashier queue';end if;
end $test$;
select set_config('request.jwt.claim.sub','d1300000-0000-4000-8000-000000000003',true);
do $test$
declare a uuid:='d1300000-0000-4000-8000-000000000011';o uuid:=current_setting('rss_test.order')::uuid; q jsonb;
begin
 q:=public.cnx_cafe_queue(a,'kitchen');
 if jsonb_array_length(q)<>1 or q->0?'total_cents' or (q->0->'items'->0->>'quantity')::int<>2 then raise exception 'kitchen privacy';end if;
 if exists(select 1 from public.cnx_cafe_payments where organization_id=a) then raise exception 'payment data exposed';end if;
 begin perform public.cnx_cafe_register_order(a,gen_random_uuid(),'[]');raise exception 'kitchen registers';exception when insufficient_privilege then null;end;
 begin perform public.cnx_cafe_transition(a,o,gen_random_uuid(),'pay',500,'cash');raise exception 'kitchen takes payment';exception when insufficient_privilege then null;end;
 begin perform public.cnx_cafe_transition(a,o,gen_random_uuid(),'deliver');raise exception 'skip state';exception when invalid_parameter_value then null;end;
 if public.cnx_cafe_transition(a,o,gen_random_uuid(),'start')<>'preparing' or public.cnx_cafe_transition(a,o,gen_random_uuid(),'ready')<>'ready' or public.cnx_cafe_transition(a,o,gen_random_uuid(),'deliver')<>'delivered' then raise exception 'lifecycle';end if;
 if jsonb_array_length(public.cnx_cafe_queue(a,'kitchen'))<>0 then raise exception 'delivered still queued';end if;
end $test$;
select set_config('request.jwt.claim.sub','d1300000-0000-4000-8000-000000000001',true);
do $test$
declare a uuid:='d1300000-0000-4000-8000-000000000011';
begin
 if (select count(*) from public.cnx_cafe_payments where organization_id=a)<>1 or (select count(*) from public.cnx_cafe_order_events where organization_id=a)<>4 then raise exception 'audit records';end if;
 if has_function_privilege('authenticated','cnx_private.cafe_register_order_internal(uuid,uuid,jsonb)','execute') or has_function_privilege('anon','public.cnx_cafe_transition(uuid,uuid,uuid,text,bigint,text)','execute') then raise exception 'unsafe function privilege';end if;
 delete from public.cnx_cafe_staff_roles where organization_id=a and role='kitchen';
end $test$;
select set_config('request.jwt.claim.sub','d1300000-0000-4000-8000-000000000003',true);
do $test$ begin
 begin perform public.cnx_cafe_queue('d1300000-0000-4000-8000-000000000011','kitchen');raise exception 'revoked kitchen access';exception when insufficient_privilege then null;end;
end $test$;
reset role;
select 'cafe_service_security_passed' as result;
rollback;
