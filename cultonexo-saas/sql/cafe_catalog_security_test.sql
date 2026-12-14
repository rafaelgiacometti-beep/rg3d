-- Run ONLY against a dedicated staging database after schema.sql and cafe_catalog_staging.sql.
-- All fixtures are synthetic and rolled back. No live legacy data is used.
begin;
insert into auth.users(id,aud,role,email,email_confirmed_at) values
 ('d1260000-0000-4000-8000-000000000001','authenticated','authenticated','cafe-manager@example.invalid',now()),
 ('d1260000-0000-4000-8000-000000000002','authenticated','authenticated','cafe-reader@example.invalid',now()),
 ('d1260000-0000-4000-8000-000000000003','authenticated','authenticated','cafe-other@example.invalid',now());
insert into public.cnx_organizations(id,slug,name) values
 ('d1260000-0000-4000-8000-000000000011','rss-cafe-test-a','Test A'),
 ('d1260000-0000-4000-8000-000000000012','rss-cafe-test-b','Test B');
insert into public.cnx_memberships(organization_id,user_id,role) values
 ('d1260000-0000-4000-8000-000000000011','d1260000-0000-4000-8000-000000000001','admin'),
 ('d1260000-0000-4000-8000-000000000011','d1260000-0000-4000-8000-000000000002','member'),
 ('d1260000-0000-4000-8000-000000000012','d1260000-0000-4000-8000-000000000003','admin');
insert into public.cnx_org_modules(organization_id,module_code,enabled) values
 ('d1260000-0000-4000-8000-000000000011','cafe',true),
 ('d1260000-0000-4000-8000-000000000012','cafe',true);
insert into public.cnx_member_modules(organization_id,user_id,module_code,access_level) values
 ('d1260000-0000-4000-8000-000000000011','d1260000-0000-4000-8000-000000000001','cafe','manage'),
 ('d1260000-0000-4000-8000-000000000011','d1260000-0000-4000-8000-000000000002','cafe','view'),
 ('d1260000-0000-4000-8000-000000000012','d1260000-0000-4000-8000-000000000003','cafe','manage');
insert into public.cnx_cafe_products(organization_id,name,category,price_cents) values
 ('d1260000-0000-4000-8000-000000000011','Test A','Test',100),
 ('d1260000-0000-4000-8000-000000000012','Test B','Test',200);
set local role authenticated;
select set_config('request.jwt.claim.sub','d1260000-0000-4000-8000-000000000001',true);
do $test$
declare a uuid:='d1260000-0000-4000-8000-000000000011'; b uuid:='d1260000-0000-4000-8000-000000000012'; n int;
begin
 if auth.uid() is distinct from 'd1260000-0000-4000-8000-000000000001'::uuid then raise exception 'invalid test identity';end if;
 if (select count(*) from public.cnx_cafe_products where organization_id in(a,b))<>1 then raise exception 'catalog isolation';end if;
 update public.cnx_cafe_products set price_cents=300 where organization_id=b;
 get diagnostics n=row_count;if n<>0 then raise exception 'cross organization update';end if;
 update public.cnx_cafe_products set price_cents=150 where organization_id=a;
 get diagnostics n=row_count;if n<>1 then raise exception 'manager cannot update own catalog';end if;
 begin
  insert into public.cnx_cafe_products(organization_id,name,category,price_cents) values(b,'Forbidden','Test',100);
  raise exception 'cross organization insert';
 exception when insufficient_privilege then null;end;
 begin
  update public.cnx_cafe_products set organization_id=b where organization_id=a;
  raise exception 'organization reassignment';
 exception when insufficient_privilege then null;end;
end $test$;
select set_config('request.jwt.claim.sub','d1260000-0000-4000-8000-000000000002',true);
do $test$
declare a uuid:='d1260000-0000-4000-8000-000000000011'; n int;
begin
 if (select count(*) from public.cnx_cafe_products where organization_id=a)<>1 then raise exception 'reader access';end if;
 update public.cnx_cafe_products set price_cents=1 where organization_id=a;
 get diagnostics n=row_count;if n<>0 then raise exception 'reader writes';end if;
 begin insert into public.cnx_cafe_products(organization_id,name,category,price_cents) values(a,'Forbidden','Test',1);raise exception 'reader inserts';
 exception when insufficient_privilege then null;end;
end $test$;
reset role;
update public.cnx_org_modules set enabled=false where organization_id='d1260000-0000-4000-8000-000000000011' and module_code='cafe';
set local role authenticated;
select set_config('request.jwt.claim.sub','d1260000-0000-4000-8000-000000000001',true);
do $test$ begin
 if exists(select 1 from public.cnx_cafe_products where organization_id='d1260000-0000-4000-8000-000000000011') then raise exception 'disabled module still visible';end if;
end $test$;
reset role;
set local role anon;
do $test$ begin
 begin perform 1 from public.cnx_cafe_products limit 1;raise exception 'anonymous catalog access';
 exception when insufficient_privilege then null;end;
end $test$;
reset role;
select 'cafe_catalog_security_passed' as result;
rollback;
