-- CultoNexo guard patch: use transaction advisory locks without granting UPDATE on account rows.
create or replace function public.cn_guard_entry()
returns trigger language plpgsql
set search_path = ''
as $$
declare
  opening bigint;
  balance_at_day bigint;
  balance_now bigint;
  day_min bigint;
  lock_account uuid;
begin
  if new.occurred_on > current_date then
    raise exception 'Uma operação futura ainda não pode ser lançada';
  end if;
  -- Do not let a client forge who/when wrote a financial movement.
  new.created_at := now();
  if (select auth.uid()) is not null then
    new.created_by := (select auth.uid());
  end if;
  -- Both accounts must be serialized, preventing concurrent outgoing deductions.
  for lock_account in
    select a.id from public.cn_accounts a
    where a.organization_id=new.organization_id
      and a.id in (new.from_account,new.to_account)
    order by a.id
  loop
    perform pg_catalog.pg_advisory_xact_lock(
      pg_catalog.hashtextextended(new.organization_id::text || ':' || lock_account::text, 0)
    );
  end loop;
  if new.kind in ('saida','transferencia') then
    select a.opening_balance_cents into opening from public.cn_accounts a
      where a.organization_id=new.organization_id and a.id=new.from_account;
    if opening is null then raise exception 'Conta de origem inexistente'; end if;

    -- Sums do not treat internal transfers as income.
    select opening+coalesce(sum(
      case
        when e.kind='entrada' and e.from_account=new.from_account then e.amount_cents
        when e.kind='saida' and e.from_account=new.from_account then -e.amount_cents
        when e.kind='transferencia' and e.from_account=new.from_account then -e.amount_cents
        when e.kind='transferencia' and e.to_account=new.from_account then e.amount_cents
        else 0 end
    ),0) into balance_at_day
    from public.cn_entries e
    where e.organization_id=new.organization_id and e.occurred_on<=new.occurred_on;

    select opening+coalesce(sum(
      case
        when e.kind='entrada' and e.from_account=new.from_account then e.amount_cents
        when e.kind='saida' and e.from_account=new.from_account then -e.amount_cents
        when e.kind='transferencia' and e.from_account=new.from_account then -e.amount_cents
        when e.kind='transferencia' and e.to_account=new.from_account then e.amount_cents
        else 0 end
    ),0) into balance_now
    from public.cn_entries e
    where e.organization_id=new.organization_id;

    -- Backdated outgoings must not invalidate any later day's balance, either.
    with daily as (
      select e.occurred_on,
        sum(case
          when e.kind='entrada' and e.from_account=new.from_account then e.amount_cents
          when e.kind='saida' and e.from_account=new.from_account then -e.amount_cents
          when e.kind='transferencia' and e.from_account=new.from_account then -e.amount_cents
          when e.kind='transferencia' and e.to_account=new.from_account then e.amount_cents
          else 0 end) as movement
      from public.cn_entries e where e.organization_id=new.organization_id
      group by e.occurred_on
    ), running as (
      select occurred_on, opening+sum(movement) over(order by occurred_on) as running_balance
      from daily
    ) select min(running_balance) into day_min from running where occurred_on>=new.occurred_on;

    if balance_at_day<new.amount_cents or balance_now<new.amount_cents or
       (day_min is not null and day_min<new.amount_cents) then
      raise exception 'Saldo insuficiente na conta para a data indicada';
    end if;
  end if;
  return new;
end;$$;
