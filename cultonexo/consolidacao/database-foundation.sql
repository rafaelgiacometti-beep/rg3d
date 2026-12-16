-- CultoNexo: optional modules and consolidation foundation. No module is enabled by this script.
begin;
create table public.cn_module_entitlements (
 organization_id uuid not null references public.cn_organizations(id) on delete restrict,
 module_key text not null check(module_key ~ '^[a-z][a-z0-9_]{1,39}$'),
 enabled boolean not null default false,
 first_contact_hours integer not null default 48 check(first_contact_hours between 1 and 720),
 updated_at timestamptz not null default now(),
 primary key(organization_id,module_key)
);
create table public.cn_module_members (
 organization_id uuid not null,
 module_key text not null,
 user_id uuid not null references auth.users(id) on delete restrict,
 display_name text not null check(char_length(btrim(display_name)) between 1 and 120),
 role text not null check(role in ('coordinator','member')),
 active boolean not null default true,
 primary key(organization_id,module_key,user_id),
 foreign key(organization_id,module_key) references public.cn_module_entitlements(organization_id,module_key) on delete restrict
);
create table public.cn_consolidation_people (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.cn_organizations(id) on delete restrict,
 module_key text generated always as ('consolidacao'::text) stored,
 name text not null check(char_length(btrim(name)) between 2 and 120),
 phone text not null check(phone ~ '^\+[1-9][0-9]{7,14}$'),
 address text check(char_length(address)<=200),
 reason text not null check(reason in ('first_visit','accepted_jesus','reconciliation','wants_church','wants_followup')),
 baptism boolean,
 other_church boolean,
 consent_at timestamptz not null,
 consent_version text not null,
 contact_allowed boolean not null default true,
 status text not null default 'new' check(status in ('new','waiting','following','meeting','integrated','no_contact')),
 assigned_to uuid,
 created_at timestamptz not null default now(),
 unique(organization_id,id),
 foreign key(organization_id,module_key,assigned_to) references public.cn_module_members(organization_id,module_key,user_id) on delete restrict
);
create table public.cn_consolidation_events (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null,
 person_id uuid not null,
 actor_id uuid not null default auth.uid() references auth.users(id) on delete restrict,
 actor_name text not null,
 channel text not null check(channel in ('whatsapp','phone','in_person','management')),
 kind text not null check(kind in ('attempt','declared_result')),
 result text check(result in ('spoke','no_answer','waiting','meeting','declined')),
 note text check(char_length(note)<=1000),
 created_at timestamptz not null default now(),
 foreign key(organization_id,person_id) references public.cn_consolidation_people(organization_id,id) on delete restrict,
 check((kind='attempt' and channel in ('whatsapp','phone') and result is null and note is null) or (kind='declared_result' and result is not null))
);
create index cn_consol_people_owner on public.cn_consolidation_people(organization_id,assigned_to);
create index cn_consol_events_person_date on public.cn_consolidation_events(organization_id,person_id,created_at desc);
alter table public.cn_module_entitlements enable row level security;
alter table public.cn_module_members enable row level security;
alter table public.cn_consolidation_people enable row level security;
alter table public.cn_consolidation_events enable row level security;
revoke all on public.cn_module_entitlements,public.cn_module_members,public.cn_consolidation_people,public.cn_consolidation_events from public,anon,authenticated;
grant select on public.cn_module_entitlements,public.cn_module_members,public.cn_consolidation_people,public.cn_consolidation_events to authenticated;
grant update(assigned_to,status,contact_allowed) on public.cn_consolidation_people to authenticated;
grant insert(organization_id,person_id,channel,kind,result,note) on public.cn_consolidation_events to authenticated;
grant all on public.cn_module_entitlements,public.cn_module_members,public.cn_consolidation_people,public.cn_consolidation_events to service_role;
create policy cn_member_self on public.cn_module_members for select to authenticated using(user_id=(select auth.uid()) and active);
create policy cn_entitlement_member on public.cn_module_entitlements for select to authenticated using(exists(select 1 from public.cn_module_members m where m.organization_id=cn_module_entitlements.organization_id and m.module_key=cn_module_entitlements.module_key and m.user_id=(select auth.uid()) and m.active));
create policy cn_people_read on public.cn_consolidation_people for select to authenticated using(exists(select 1 from public.cn_module_members m join public.cn_module_entitlements e using(organization_id,module_key) where m.organization_id=cn_consolidation_people.organization_id and m.module_key='consolidacao' and m.user_id=(select auth.uid()) and m.active and e.enabled and (m.role='coordinator' or cn_consolidation_people.assigned_to=m.user_id)));
create policy cn_people_coordinator_update on public.cn_consolidation_people for update to authenticated using(exists(select 1 from public.cn_module_members m join public.cn_module_entitlements e using(organization_id,module_key) where m.organization_id=cn_consolidation_people.organization_id and m.module_key='consolidacao' and m.user_id=(select auth.uid()) and m.active and e.enabled and m.role='coordinator')) with check(exists(select 1 from public.cn_module_members m join public.cn_module_entitlements e using(organization_id,module_key) where m.organization_id=cn_consolidation_people.organization_id and m.module_key='consolidacao' and m.user_id=(select auth.uid()) and m.active and e.enabled and m.role='coordinator'));
create policy cn_events_read on public.cn_consolidation_events for select to authenticated using(exists(select 1 from public.cn_consolidation_people p where p.organization_id=cn_consolidation_events.organization_id and p.id=cn_consolidation_events.person_id));
create policy cn_events_insert on public.cn_consolidation_events for insert to authenticated with check(actor_id=(select auth.uid()) and exists(select 1 from public.cn_consolidation_people p where p.organization_id=cn_consolidation_events.organization_id and p.id=cn_consolidation_events.person_id and p.contact_allowed and p.status<>'no_contact'));
create function public.cn_consolidation_stamp_event() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if auth.uid() is null then raise exception 'Authenticated actor required'; end if;
 new.actor_id:=auth.uid();
 new.created_at:=now();
 select m.display_name into new.actor_name from public.cn_module_members m where m.organization_id=new.organization_id and m.module_key='consolidacao' and m.user_id=new.actor_id and m.active;
 if new.actor_name is null then raise exception 'Module membership required'; end if;
 return new;
end;
$$;
revoke all on function public.cn_consolidation_stamp_event() from public,anon,authenticated;
create trigger cn_consol_stamp before insert on public.cn_consolidation_events for each row execute function public.cn_consolidation_stamp_event();
commit;
