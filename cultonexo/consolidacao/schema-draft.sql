-- CultoNexo: proposed additive migration, based on existing cn_organizations(id).
-- Apply only to the verified CultoNexo database after staging validation.
begin;
create schema if not exists cn_security;
revoke all on schema cn_security from public;
grant usage on schema cn_security to authenticated;

create table public.cn_platform_admins (
  user_id uuid primary key references auth.users(id) on delete cascade
);
create table public.cn_module_access (
  organization_id uuid not null references public.cn_organizations(id) on delete restrict,
  module_key text not null check(module_key in ('consolidacao','cafe','contagem','financeiro','escalas')),
  enabled boolean not null default false,
  changed_at timestamptz not null default now(),
  changed_by uuid references auth.users(id) on delete set null,
  primary key(organization_id,module_key)
);
create table public.cn_module_members (
  organization_id uuid not null,
  module_key text not null,
  user_id uuid not null references auth.users(id) on delete cascade,
  role text not null check(role in ('coordinator','member')),
  display_name text not null check(char_length(trim(display_name)) between 2 and 120),
  active boolean not null default true,
  primary key(organization_id,module_key,user_id),
  foreign key(organization_id,module_key) references public.cn_module_access on delete restrict
);
create table public.cn_welcome_people (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null references public.cn_organizations(id) on delete restrict,
  full_name text not null check(char_length(trim(full_name)) between 2 and 120),
  phone text not null check(phone ~ '^\+[1-9][0-9]{7,14}$'),
  address text check(char_length(address)<=200),
  baptism text check(baptism in ('yes','no','undisclosed')),
  other_church text check(other_church in ('yes','no','undisclosed')),
  reason text not null check(reason in ('visit','accepted','reconciled','join','followup')),
  contact_consent_at timestamptz not null default now(),
  consent_version text not null check(char_length(consent_version) between 1 and 64),
  consent_withdrawn_at timestamptz,
  assigned_to uuid references auth.users(id) on delete set null,
  status text not null default 'new' check(status in ('new','waiting','following','scheduled','integrated','no_contact')),
  next_contact_at timestamptz,
  created_at timestamptz not null default now(),
  unique(organization_id,id)
);
create table public.cn_welcome_events (
  id uuid primary key default gen_random_uuid(),
  organization_id uuid not null,
  person_id uuid not null,
  actor_id uuid not null default auth.uid() references auth.users(id) on delete restrict,
  actor_name text not null,
  channel text not null check(channel in ('whatsapp','phone','in_person')),
  kind text not null check(kind in ('attempt','reported_outcome')),
  outcome text check(outcome in ('spoken','no_answer','waiting','scheduled','declined')),
  note text check(char_length(note)<=1000),
  created_at timestamptz not null default now(),
  foreign key(organization_id,person_id) references public.cn_welcome_people(organization_id,id) on delete cascade,
  check((kind='attempt' and outcome is null and note is null and channel in ('whatsapp','phone')) or (kind='reported_outcome' and outcome is not null))
);
create index cn_welcome_assignee_idx on public.cn_welcome_people(organization_id,assigned_to);
create index cn_welcome_events_person_idx on public.cn_welcome_events(organization_id,person_id,created_at desc);
alter table public.cn_platform_admins enable row level security;
alter table public.cn_module_access enable row level security;
alter table public.cn_module_members enable row level security;
alter table public.cn_welcome_people enable row level security;
alter table public.cn_welcome_events enable row level security;
revoke all on public.cn_platform_admins,public.cn_module_access,public.cn_module_members,public.cn_welcome_people,public.cn_welcome_events from public,anon,authenticated;

-- The administrative account must be provisioned by trusted migration/operator using a verified auth user ID.
-- No email claims or client-editable metadata grant access. Platform admins manage licences, not pastoral records.
create function cn_security.is_platform_admin() returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from public.cn_platform_admins a where a.user_id=auth.uid())
$$;
create function cn_security.module_role(org uuid, module text) returns text language sql stable security definer set search_path='' as $$
 select m.role from public.cn_module_members m join public.cn_module_access a using(organization_id,module_key)
 where m.organization_id=org and m.module_key=module and m.user_id=auth.uid() and m.active and a.enabled
$$;
revoke all on function cn_security.is_platform_admin(),cn_security.module_role(uuid,text) from public,anon;
grant execute on function cn_security.is_platform_admin(),cn_security.module_role(uuid,text) to authenticated;

create policy module_read on public.cn_module_access for select to authenticated using(cn_security.is_platform_admin() or cn_security.module_role(organization_id,module_key) is not null);
create policy module_add on public.cn_module_access for insert to authenticated with check(cn_security.is_platform_admin() and changed_by=auth.uid());
create policy module_change on public.cn_module_access for update to authenticated using(cn_security.is_platform_admin()) with check(cn_security.is_platform_admin() and changed_by=auth.uid());
grant select on public.cn_module_access to authenticated;
grant insert(organization_id,module_key,enabled,changed_by),update(enabled,changed_by) on public.cn_module_access to authenticated;
create function cn_security.module_change_stamp() returns trigger language plpgsql set search_path='' as $$begin new.changed_at=now();return new;end$$;
create trigger module_change_stamp before insert or update on public.cn_module_access for each row execute function cn_security.module_change_stamp();
revoke all on function cn_security.module_change_stamp() from public,anon,authenticated;

create policy member_read on public.cn_module_members for select to authenticated using(cn_security.is_platform_admin() or user_id=auth.uid() or cn_security.module_role(organization_id,module_key)='coordinator');
create policy member_add on public.cn_module_members for insert to authenticated with check(cn_security.is_platform_admin());
create policy member_change on public.cn_module_members for update to authenticated using(cn_security.is_platform_admin()) with check(cn_security.is_platform_admin());
grant select on public.cn_module_members to authenticated;
grant insert(organization_id,module_key,user_id,role,display_name,active),update(role,display_name,active) on public.cn_module_members to authenticated;

create policy people_read on public.cn_welcome_people for select to authenticated using(
 cn_security.module_role(organization_id,'consolidacao')='coordinator' or
 (cn_security.module_role(organization_id,'consolidacao')='member' and assigned_to=auth.uid())
);
create policy people_add on public.cn_welcome_people for insert to authenticated with check(
 cn_security.module_role(organization_id,'consolidacao')='coordinator' and assigned_to is null and status='new'
);
create policy people_change on public.cn_welcome_people for update to authenticated using(
 cn_security.module_role(organization_id,'consolidacao')='coordinator'
) with check(cn_security.module_role(organization_id,'consolidacao')='coordinator' and
 (assigned_to is null or exists(select 1 from public.cn_module_members m where m.organization_id=cn_welcome_people.organization_id and m.module_key='consolidacao' and m.user_id=assigned_to and m.active)));
grant select on public.cn_welcome_people to authenticated;
grant insert(organization_id,full_name,phone,address,baptism,other_church,reason,consent_version) on public.cn_welcome_people to authenticated;
grant update(assigned_to,status,next_contact_at,consent_withdrawn_at) on public.cn_welcome_people to authenticated;

-- Author identity and timestamp are written by the database, never supplied by a browser.
create function cn_security.welcome_event_stamp() returns trigger language plpgsql set search_path='' as $
begin
  new.actor_id=auth.uid();
  new.created_at=now();
  select m.display_name into new.actor_name from public.cn_module_members m
   where m.organization_id=new.organization_id and m.module_key='consolidacao' and m.user_id=auth.uid() and m.active;
  if new.actor_name is null then raise exception 'Access denied'; end if;
  return new;
end
$;
create trigger welcome_event_stamp before insert on public.cn_welcome_events for each row execute function cn_security.welcome_event_stamp();
revoke all on function cn_security.welcome_event_stamp() from public,anon,authenticated;

create policy event_read on public.cn_welcome_events for select to authenticated using(
 exists(select 1 from public.cn_welcome_people p where p.organization_id=cn_welcome_events.organization_id and p.id=cn_welcome_events.person_id)
);
create policy event_add on public.cn_welcome_events for insert to authenticated with check(
 actor_id=auth.uid() and exists(select 1 from public.cn_welcome_people p where p.organization_id=cn_welcome_events.organization_id and p.id=cn_welcome_events.person_id and p.consent_withdrawn_at is null and p.status<>'no_contact')
);
grant select on public.cn_welcome_events to authenticated;
grant insert(organization_id,person_id,channel,kind,outcome,note) on public.cn_welcome_events to authenticated;
-- No anonymous write/read grants; public intake requires a rate-limited server endpoint.
-- No automatic activation, no existing module policies altered, no personal data seeded.
commit;
