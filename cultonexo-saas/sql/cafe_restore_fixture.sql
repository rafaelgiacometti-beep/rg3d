-- Disposable CI database only. Persistent synthetic fixture for dump/restore.
insert into auth.users(id,aud,role,email,email_confirmed_at) values
 ('d1340000-0000-4000-8000-000000000001','authenticated','authenticated','rss-restore-a@example.invalid',now()),
 ('d1340000-0000-4000-8000-000000000002','authenticated','authenticated','rss-restore-b@example.invalid',now());
insert into public.cnx_organizations(id,slug,name) values
 ('d1340000-0000-4000-8000-000000000011','rss-restore-a','Restore fixture'),
 ('d1340000-0000-4000-8000-000000000012','rss-restore-b','Restore isolated');
insert into public.cnx_memberships(organization_id,user_id,role) values
 ('d1340000-0000-4000-8000-000000000011','d1340000-0000-4000-8000-000000000001','admin'),
 ('d1340000-0000-4000-8000-000000000012','d1340000-0000-4000-8000-000000000002','admin');
insert into public.cnx_org_modules(organization_id,module_code,enabled) values
 ('d1340000-0000-4000-8000-000000000011','cafe',true),
 ('d1340000-0000-4000-8000-000000000012','cafe',true);
insert into public.cnx_member_modules(organization_id,user_id,module_code,access_level) values
 ('d1340000-0000-4000-8000-000000000011','d1340000-0000-4000-8000-000000000001','cafe','manage'),
 ('d1340000-0000-4000-8000-000000000012','d1340000-0000-4000-8000-000000000002','cafe','manage');
insert into public.cnx_cafe_products(organization_id,id,name,category,price_cents,active,stock_tracked) values
 ('d1340000-0000-4000-8000-000000000011','d1340000-0000-4000-8000-000000000021','Synthetic item','food',250,true,true);
begin;
set local role authenticated;
select set_config('request.jwt.claim.sub','d1340000-0000-4000-8000-000000000001',true);
do $test$
declare a uuid:='d1340000-0000-4000-8000-000000000011';p uuid:='d1340000-0000-4000-8000-000000000021';o uuid;
begin
 perform public.cnx_cafe_adjust_stock(a,p,10,'Restore fixture',gen_random_uuid());
 o:=public.cnx_cafe_register_order(a,gen_random_uuid(),jsonb_build_array(jsonb_build_object('product_id',p,'quantity',2)));
 perform public.cnx_cafe_transition(a,o,gen_random_uuid(),'pay',500,'cash');
end $test$;
commit;
