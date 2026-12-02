-- CultoNexo finance backend v1: entirely additive to existing Lagoinha Café database.
-- Do not put finance data in tables from Cafe, Contagem or RG3D.
-- No members are provisioned by this migration: finance access is DENIED until an admin grants it.
-- Postgres 17, Supabase Auth UUIDs and RLS.
create table public.cn_organizations (
 id uuid primary key default gen_random_uuid(),
 name text not null check (char_length(btrim(name)) between 2 and 120),
 created_at timestamptz not null default now()
);
create table public.cn_memberships (
 organization_id uuid not null references public.cn_organizations(id) on delete restrict,
 user_id uuid not null references auth.users(id) on delete cascade,
 role text not null check (role in ('pastor','financeiro')),
 active boolean not null default true,
 assigned_at timestamptz not null default now(),
 primary key (organization_id,user_id)
);
create index cn_memberships_user_idx on public.cn_memberships(user_id, active, organization_id);
create table public.cn_accounts (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.cn_organizations(id) on delete restrict,
 kind text not null check (kind in ('caixa','banco')),
 name text not null check(char_length(btrim(name)) between 2 and 100),
 opening_balance_cents bigint not null default 0 check (opening_balance_cents >= 0),
 created_at timestamptz not null default now(),
 unique(organization_id,id),
 unique(organization_id,kind)
);
create table public.cn_entries (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.cn_organizations(id) on delete restrict,
 occurred_on date not null default current_date,
 kind text not null check(kind in ('entrada','saida','transferencia')),
 amount_cents bigint not null check(amount_cents between 1 and 100000000000),
 from_account uuid not null,
 to_account uuid,
 category text,
 ministry text,
 merchant text,
 channel text,
 reference text,
 notes text,
 created_by uuid not null default auth.uid() references auth.users(id) on delete restrict,
 created_at timestamptz not null default now(),
 unique(organization_id,id),
 foreign key(organization_id,from_account) references public.cn_accounts(organization_id,id) on delete restrict,
 foreign key(organization_id,to_account) references public.cn_accounts(organization_id,id) on delete restrict,
 constraint cn_entry_shape check (
   (kind='entrada' and to_account is null and char_length(btrim(coalesce(category,''))) between 2 and 100)
   or
   (kind='saida' and to_account is null and char_length(btrim(coalesce(category,''))) between 2 and 100
    and char_length(btrim(coalesce(merchant,''))) between 2 and 100
    and char_length(btrim(coalesce(ministry,''))) between 2 and 100)
   or
   (kind='transferencia' and to_account is not null and to_account<>from_account)
 ),
 constraint cn_entry_lengths check (
   char_length(coalesce(category,''))<=100 and char_length(coalesce(ministry,''))<=100
   and char_length(coalesce(merchant,''))<=100 and char_length(coalesce(channel,''))<=70
   and char_length(coalesce(reference,''))<=100 and char_length(coalesce(notes,''))<=500
 )
);
create index cn_entries_org_date on public.cn_entries(organization_id,occurred_on desc,created_at desc);
create index cn_entries_source_date on public.cn_entries(organization_id,from_account,occurred_on);
create index cn_entries_dest_date on public.cn_entries(organization_id,to_account,occurred_on) where to_account is not null;

create table public.cn_cash_checks (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.cn_organizations(id) on delete restrict,
 account_id uuid not null,
 checked_on date not null default current_date,
 counted_cents bigint not null check(counted_cents >=0),
 note text not null default '' check(char_length(note)<=500),
 created_by uuid not null default auth.uid() references auth.users(id) on delete restrict,
 created_at timestamptz not null default now(),
 foreign key(organization_id,account_id) references public.cn_accounts(organization_id,id) on delete restrict
);
create index cn_cash_checks_org_date on public.cn_cash_checks(organization_id,checked_on desc);

-- A server-side guard locks accounts in fixed order so concurrent outgoing entries cannot overdraw.
-- Ledger is append-only for v1. Corrections/voids need a dedicated audited reversal flow.
create function public.cn_guard_entry()
returns trigger language plpgsql
set search_path = ''
as $$
declare
  opening bigint;
  balance_at_day bigint;
  balance_now bigint;
  day_min bigint;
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
  perform 1 from public.cn_accounts a
   where a.organization_id=new.organization_id
     and a.id in (new.from_account,new.to_account)
   order by a.id for update;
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
create trigger cn_validate_entry_before_insert
before insert on public.cn_entries for each row execute function public.cn_guard_entry();

create function public.cn_guard_check()
returns trigger language plpgsql
set search_path = ''
as $$
begin
  if new.checked_on>current_date then raise exception 'Data de conferência futura'; end if;
  new.created_at := now();
  if (select auth.uid()) is not null then new.created_by := (select auth.uid()); end if;
  return new;
end;$$;
create trigger cn_validate_check_before_insert
before insert on public.cn_cash_checks for each row execute function public.cn_guard_check();

-- Revoke all default public/anon privileges; only signed-in finance staff may read/write.
revoke all on table public.cn_organizations,public.cn_memberships,public.cn_accounts,public.cn_entries,public.cn_cash_checks from public,anon,authenticated;
grant select on table public.cn_organizations,public.cn_memberships,public.cn_accounts,public.cn_entries,public.cn_cash_checks to authenticated;
grant insert on table public.cn_entries,public.cn_cash_checks to authenticated;

alter table public.cn_organizations enable row level security;
alter table public.cn_memberships enable row level security;
alter table public.cn_accounts enable row level security;
alter table public.cn_entries enable row level security;
alter table public.cn_cash_checks enable row level security;

-- A user sees only their own active membership.
create policy cn_member_self on public.cn_memberships
  for select to authenticated using(user_id=(select auth.uid()) and active=true);
create policy cn_org_visible on public.cn_organizations
  for select to authenticated using(exists(select 1 from public.cn_memberships m
    where m.organization_id=id and m.user_id=(select auth.uid()) and m.active
    and m.role in ('financeiro','pastor')));
create policy cn_accounts_visible on public.cn_accounts
  for select to authenticated using(exists(select 1 from public.cn_memberships m
    where m.organization_id=cn_accounts.organization_id and m.user_id=(select auth.uid()) and m.active
    and m.role in ('financeiro','pastor')));
create policy cn_entries_visible on public.cn_entries
  for select to authenticated using(exists(select 1 from public.cn_memberships m
    where m.organization_id=cn_entries.organization_id and m.user_id=(select auth.uid()) and m.active
    and m.role in ('financeiro','pastor')));
create policy cn_entries_add on public.cn_entries
  for insert to authenticated with check(
    created_by=(select auth.uid())
    and exists(select 1 from public.cn_memberships m where
      m.organization_id=cn_entries.organization_id and m.user_id=(select auth.uid())
      and m.active and m.role in ('financeiro','pastor'))
  );
create policy cn_checks_visible on public.cn_cash_checks
  for select to authenticated using(exists(select 1 from public.cn_memberships m
    where m.organization_id=cn_cash_checks.organization_id and m.user_id=(select auth.uid()) and m.active
    and m.role in ('financeiro','pastor')));
create policy cn_checks_add on public.cn_cash_checks
  for insert to authenticated with check(
    created_by=(select auth.uid())
    and exists(select 1 from public.cn_memberships m
      where m.organization_id=cn_cash_checks.organization_id and m.user_id=(select auth.uid())
      and m.active and m.role in ('financeiro','pastor'))
  );

-- Prevent invoking trigger helpers as API functions.
revoke execute on function public.cn_guard_entry(),public.cn_guard_check() from public,anon,authenticated;

-- Seed only an empty organization (no members, no financial data, no real balances).
insert into public.cn_organizations(name) values ('Lagoinha Pombal');
insert into public.cn_accounts(organization_id,kind,name)
  select id,'caixa','Caixa físico' from public.cn_organizations where name='Lagoinha Pombal';
insert into public.cn_accounts(organization_id,kind,name)
  select id,'banco','Banco' from public.cn_organizations where name='Lagoinha Pombal';
