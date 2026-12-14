-- Disposable test database only.
begin;
insert into auth.users(id,aud,role,email,email_confirmed_at) values
 ('d1350000-0000-4000-8000-000000000001','authenticated','authenticated','qr-a@example.invalid',now()),
 ('d1350000-0000-4000-8000-000000000002','authenticated','authenticated','qr-b@example.invalid',now());
insert into public.cnx_organizations(id,slug,name) values
 ('d1350000-0000-4000-8000-000000000011','rss-qr-a','Test A'),
 ('d1350000-0000-4000-8000-000000000012','rss-qr-b','Test B');
insert into public.cnx_memberships(organization_id,user_id,role) values
 ('d1350000-0000-4000-8000-000000000011','d1350000-0000-4000-8000-000000000001','admin'),
 ('d1350000-0000-4000-8000-000000000012','d1350000-0000-4000-8000-000000000002','admin');
insert into public.cnx_org_modules(organization_id,module_code,enabled) values
 ('d1350000-0000-4000-8000-000000000011','cafe',true),
 ('d1350000-0000-4000-8000-000000000012','cafe',true);
insert into public.cnx_member_modules(organization_id,user_id,module_code,access_level) values
 ('d1350000-0000-4000-8000-000000000011','d1350000-0000-4000-8000-000000000001','cafe','manage'),
 ('d1350000-0000-4000-8000-000000000012','d1350000-0000-4000-8000-000000000002','cafe','manage');
insert into public.cnx_cafe_settings(organization_id,display_name) values
 ('d1350000-0000-4000-8000-000000000011','Test Cafe A'),
 ('d1350000-0000-4000-8000-000000000012','Test Cafe B');
insert into public.cnx_cafe_products(organization_id,id,name,category,price_cents,active,stock_tracked) values
 ('d1350000-0000-4000-8000-000000000011','d1350000-0000-4000-8000-000000000021','Test A item','food',250,true,true),
 ('d1350000-0000-4000-8000-000000000012','d1350000-0000-4000-8000-000000000022','Test B item','food',300,true,false);
set local role authenticated;
select set_config('request.jwt.claim.sub','d1350000-0000-4000-8000-000000000001',true);
do $t$
declare a uuid:='d1350000-0000-4000-8000-000000000011';b uuid:='d1350000-0000-4000-8000-000000000012';
begin
 perform public.cnx_cafe_adjust_stock(a,'d1350000-0000-4000-8000-000000000021',10,'QR test stock',gen_random_uuid());
 perform set_config('rss_test.qr_token',public.cnx_cafe_qr_rotate(a,true),true);
 begin perform public.cnx_cafe_qr_rotate(b,true);raise exception 'cross tenant rotation';exception when insufficient_privilege then null;end;
 if has_function_privilege('authenticated','public.cnx_cafe_qr_submit(text,uuid,text,uuid,text,jsonb)','execute') then raise exception 'client gateway bypass';end if;
end $t$;
reset role;
set local role anon;
do $t$ begin
 if has_function_privilege('anon','public.cnx_cafe_qr_menu(text)','execute') or has_function_privilege('anon','public.cnx_cafe_qr_submit(text,uuid,text,uuid,text,jsonb)','execute') or has_table_privilege('anon','cnx_private.cafe_qr_requests','select') then raise exception 'anonymous database exposure';end if;
end $t$;
reset role;
set local role service_role;
do $t$
declare t text:=current_setting('rss_test.qr_token');q jsonb;r uuid:=gen_random_uuid();id uuid;
 items jsonb:=jsonb_build_array(jsonb_build_object('product_id','d1350000-0000-4000-8000-000000000021','quantity',2,'price_cents',1));
begin
 q:=public.cnx_cafe_qr_menu(t);
 if q->>'name'<>'Test Cafe A' or jsonb_array_length(q->'products')<>1 or q->'products'->0->>'name'<>'Test A item' then raise exception 'menu tenant isolation';end if;
 begin perform public.cnx_cafe_qr_menu(repeat('0',64));raise exception 'invalid token';exception when invalid_parameter_value then null;end;
 id:=public.cnx_cafe_qr_submit(t,r,'cafe',null,'Test visitor',items);
 if public.cnx_cafe_qr_submit(t,r,'cafe',null,'Test visitor',items)<>id then raise exception 'duplicate request';end if;
 begin perform public.cnx_cafe_qr_submit(t,r,'cafe',null,'Different',items);raise exception 'changed retry';exception when invalid_parameter_value then null;end;
 begin perform public.cnx_cafe_qr_submit(t,gen_random_uuid(),'cafe',null,'Test visitor',jsonb_build_array(jsonb_build_object('product_id','d1350000-0000-4000-8000-000000000022','quantity',1)));raise exception 'other tenant product';exception when invalid_parameter_value then null;end;
 perform set_config('rss_test.qr_request',id::text,true);
end $t$;
reset role;
set local role authenticated;
select set_config('request.jwt.claim.sub','d1350000-0000-4000-8000-000000000002',true);
do $t$
declare a uuid:='d1350000-0000-4000-8000-000000000011';id uuid:=current_setting('rss_test.qr_request')::uuid;
begin
 begin perform public.cnx_cafe_qr_queue(a);raise exception 'cross tenant queue';exception when insufficient_privilege then null;end;
 begin perform public.cnx_cafe_qr_resolve(a,id,true);raise exception 'cross tenant acceptance';exception when insufficient_privilege then null;end;
end $t$;
select set_config('request.jwt.claim.sub','d1350000-0000-4000-8000-000000000001',true);
do $t$
declare a uuid:='d1350000-0000-4000-8000-000000000011';id uuid:=current_setting('rss_test.qr_request')::uuid;p uuid:='d1350000-0000-4000-8000-000000000021';
begin
 if jsonb_array_length(public.cnx_cafe_qr_queue(a))<>1 then raise exception 'pending queue';end if;
 if exists(select 1 from public.cnx_cafe_orders where organization_id=a) or (select quantity from public.cnx_cafe_stock where organization_id=a and product_id=p)<>10 then raise exception 'premature reservation';end if;
 if public.cnx_cafe_qr_resolve(a,id,true)<>'accepted' or public.cnx_cafe_qr_resolve(a,id,true)<>'accepted' then raise exception 'accept retry';end if;
 if (select count(*) from public.cnx_cafe_orders where organization_id=a and total_cents=500)<>1 or (select quantity from public.cnx_cafe_stock where organization_id=a and product_id=p)<>8 then raise exception 'server pricing or stock';end if;
 if jsonb_array_length(public.cnx_cafe_qr_queue(a))<>0 then raise exception 'resolved queue';end if;
 perform public.cnx_cafe_qr_rotate(a,false);
end $t$;
reset role;
set local role service_role;
do $t$ begin
 begin perform public.cnx_cafe_qr_menu(current_setting('rss_test.qr_token'));raise exception 'revoked token';exception when invalid_parameter_value then null;end;
end $t$;
reset role;
select 'qr_intake_security_passed' as result;
rollback;
