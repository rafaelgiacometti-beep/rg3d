-- Run on the restored disposable database.
begin read only;
set local role authenticated;
select set_config('request.jwt.claim.sub','d1340000-0000-4000-8000-000000000001',true);
do $test$
declare a uuid:='d1340000-0000-4000-8000-000000000011';p uuid:='d1340000-0000-4000-8000-000000000021';d date:=(now() at time zone 'Europe/Lisbon')::date;q jsonb;
begin
 if (select count(*) from public.cnx_cafe_products where organization_id=a)<>1 then raise exception 'product restore';end if;
 if (select quantity from public.cnx_cafe_stock where organization_id=a and product_id=p)<>8 then raise exception 'stock restore';end if;
 if (select count(*) from public.cnx_cafe_payments where organization_id=a and amount_cents=500)<>1 then raise exception 'payment restore';end if;
 if (select count(*) from public.cnx_cafe_order_events where organization_id=a and new_status='paid')<>1 then raise exception 'audit restore';end if;
 q:=public.cnx_cafe_finance_summary(a,d,d);
 if (select sum((x->>'cents')::bigint) from jsonb_array_elements(q->'receipts') x)<>500 then raise exception 'finance restore';end if;
end $test$;
select set_config('request.jwt.claim.sub','d1340000-0000-4000-8000-000000000002',true);
do $test$ begin
 if exists(select 1 from public.cnx_cafe_products) or exists(select 1 from public.cnx_cafe_payments) or exists(select 1 from public.cnx_cafe_order_events) then raise exception 'restored tenant isolation failed';end if;
end $test$;
reset role;
select 'synthetic_backup_restore_security_passed' as result;
rollback;
