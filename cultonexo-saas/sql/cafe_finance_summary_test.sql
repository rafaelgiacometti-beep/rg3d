-- Disposable database only. Verify historical/native receipts and access boundaries.
begin;
insert into auth.users(id,aud,role,email,email_confirmed_at) values
 ('d1330000-0000-4000-8000-000000000001','authenticated','authenticated','cafe-finance-manager@example.invalid',now()),
 ('d1330000-0000-4000-8000-000000000002','authenticated','authenticated','cafe-finance-reader@example.invalid',now()),
 ('d1330000-0000-4000-8000-000000000003','authenticated','authenticated','cafe-finance-other@example.invalid',now());
insert into public.cnx_organizations(id,slug,name) values
 ('d1330000-0000-4000-8000-000000000011','rss-finance-a','Test A'),
 ('d1330000-0000-4000-8000-000000000012','rss-finance-b','Test B');
insert into public.cnx_memberships(organization_id,user_id,role) values
 ('d1330000-0000-4000-8000-000000000011','d1330000-0000-4000-8000-000000000001','admin'),
 ('d1330000-0000-4000-8000-000000000011','d1330000-0000-4000-8000-000000000002','financeiro'),
 ('d1330000-0000-4000-8000-000000000012','d1330000-0000-4000-8000-000000000003','financeiro');
insert into public.cnx_org_modules(organization_id,module_code,enabled) values
 ('d1330000-0000-4000-8000-000000000011','cafe',true),('d1330000-0000-4000-8000-000000000011','financeiro',true),
 ('d1330000-0000-4000-8000-000000000012','cafe',true),('d1330000-0000-4000-8000-000000000012','financeiro',true);
insert into public.cnx_member_modules(organization_id,user_id,module_code,access_level) values
 ('d1330000-0000-4000-8000-000000000011','d1330000-0000-4000-8000-000000000001','cafe','manage'),
 ('d1330000-0000-4000-8000-000000000011','d1330000-0000-4000-8000-000000000002','financeiro','view'),
 ('d1330000-0000-4000-8000-000000000012','d1330000-0000-4000-8000-000000000003','financeiro','view');
insert into public.cnx_cafe_orders(organization_id,id,request_id,created_by,total_cents,status,channel) values
 ('d1330000-0000-4000-8000-000000000011','d1330000-0000-4000-8000-000000000021',gen_random_uuid(),'d1330000-0000-4000-8000-000000000001',500,'paid','cafe'),
 ('d1330000-0000-4000-8000-000000000011','d1330000-0000-4000-8000-000000000022',gen_random_uuid(),'d1330000-0000-4000-8000-000000000001',300,'registered','cafe');
insert into public.cnx_cafe_payments(organization_id,order_id,request_id,amount_cents,method,actor) values
 ('d1330000-0000-4000-8000-000000000011','d1330000-0000-4000-8000-000000000021',gen_random_uuid(),500,'cash','d1330000-0000-4000-8000-000000000001');
insert into public.cnx_cafe_history_orders(organization_id,source,legacy_id,created_at,paid_at,total_cents,status,payment_status) values
 ('d1330000-0000-4000-8000-000000000011','marmitex',gen_random_uuid(),now(),now(),1000,'delivered','paid'),
 ('d1330000-0000-4000-8000-000000000011','cafe',gen_random_uuid(),now(),null,400,'ready','paid'),
 ('d1330000-0000-4000-8000-000000000011','cafe',gen_random_uuid(),now(),null,700,'cancelled','cancelled');
insert into cnx_private.cafe_import_archive(organization_id,source_table,rows_json,row_count)
 values('d1330000-0000-4000-8000-000000000011','cafe_expenses',jsonb_build_array(jsonb_build_object('expense_date',(now() at time zone 'Europe/Lisbon')::date,'amount_cents',200)),1);
set local role authenticated;
select set_config('request.jwt.claim.sub','d1330000-0000-4000-8000-000000000002',true);
do $test$
declare a uuid:='d1330000-0000-4000-8000-000000000011';b uuid:='d1330000-0000-4000-8000-000000000012';d date:=(now() at time zone 'Europe/Lisbon')::date;q jsonb;
begin
 q:=public.cnx_cafe_finance_summary(a,d,d);
 if (select sum((x->>'cents')::bigint) from jsonb_array_elements(q->'receipts') x)<>1900 or jsonb_array_length(q->'receipts')<>3 then raise exception 'receipt totals';end if;
 if (q->>'legacy_expenses_cents')::int<>200 or (q->>'legacy_receipts_without_paid_at')::int<>1 or (q->>'accounting_posted')::boolean then raise exception 'reconciliation flags';end if;
 if exists(select 1 from public.cnx_cafe_payments) or exists(select 1 from public.cnx_cafe_history_orders) then raise exception 'finance has individual record access';end if;
 begin perform public.cnx_cafe_finance_summary(b,d,d);raise exception 'cross organization finance';exception when insufficient_privilege then null;end;
 begin perform public.cnx_cafe_finance_summary(a,d-400,d);raise exception 'unbounded period';exception when invalid_parameter_value then null;end;
end $test$;
reset role;
select 'cafe_finance_summary_passed' as result;
rollback;
