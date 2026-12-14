-- STAGING ONLY: aggregate financial handoff, no automatic accounting entries.
-- Historical and new payments are separate sources; never re-post imported receipts.
begin;
create function cnx_private.cafe_finance_summary(p_org uuid,p_start date,p_end date)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare v_rows jsonb;v_expenses bigint;v_missing bigint;
begin
 if auth.uid() is null or not (
  cnx_private.can_use_module(p_org,'cafe','manage') or
  (cnx_private.can_use_module(p_org,'financeiro','view') and exists(select 1 from public.cnx_org_modules where organization_id=p_org and module_code='cafe' and enabled))
 ) then raise exception 'Access denied' using errcode='42501';end if;
 if p_start is null or p_end is null or p_end<p_start or p_end-p_start>366 then raise exception 'Invalid period' using errcode='22023';end if;
 with receipts as (
  select o.channel as source,'native'::text as origin,p.amount_cents as amount
  from public.cnx_cafe_payments p join public.cnx_cafe_orders o on o.organization_id=p.organization_id and o.id=p.order_id
  where p.organization_id=p_org and (p.created_at at time zone 'Europe/Lisbon')::date between p_start and p_end
  union all
  select h.source,'legacy',h.total_cents from public.cnx_cafe_history_orders h
  where h.organization_id=p_org and h.payment_status='paid' and (coalesce(h.paid_at,h.created_at) at time zone 'Europe/Lisbon')::date between p_start and p_end
 ), totals as (select source,origin,count(*) as receipts,coalesce(sum(amount),0) as cents from receipts group by source,origin)
 select coalesce(jsonb_agg(to_jsonb(t) order by t.source,t.origin),'[]'::jsonb) into v_rows from totals t;
 select coalesce(sum(x.amount_cents),0) into v_expenses
 from cnx_private.cafe_import_archive a cross join lateral jsonb_to_recordset(a.rows_json) as x(expense_date date,amount_cents bigint)
 where a.organization_id=p_org and a.source_table='cafe_expenses' and x.expense_date between p_start and p_end;
 select count(*) into v_missing from public.cnx_cafe_history_orders where organization_id=p_org and payment_status='paid' and paid_at is null and (created_at at time zone 'Europe/Lisbon')::date between p_start and p_end;
 return jsonb_build_object('start',p_start,'end',p_end,'currency','EUR','receipts',v_rows,'legacy_expenses_cents',v_expenses,'legacy_receipts_without_paid_at',v_missing,'accounting_posted',false);
end $$;
revoke all on function cnx_private.cafe_finance_summary(uuid,date,date) from public,anon,authenticated;
grant execute on function cnx_private.cafe_finance_summary(uuid,date,date) to authenticated;
create function public.cnx_cafe_finance_summary(p_org uuid,p_start date,p_end date)
returns jsonb language sql stable security invoker set search_path='' as $$ select cnx_private.cafe_finance_summary(p_org,p_start,p_end) $$;
revoke all on function public.cnx_cafe_finance_summary(uuid,date,date) from public,anon,authenticated;
grant execute on function public.cnx_cafe_finance_summary(uuid,date,date) to authenticated;
commit;
