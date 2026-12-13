-- CultoNexo SaaS: schema v0.1 for a DEDICATED, NEW Supabase project.
-- Review before execution. Do not apply to the existing Lagoinha Café/Contagem project.
-- Organization provisioning, module licensing, and initial owner membership are service-only.
begin;

create schema if not exists cnx_private;
revoke all on schema cnx_private from public, anon, authenticated;
grant usage on schema cnx_private to authenticated;

create table public.cnx_organizations (
 id uuid primary key default gen_random_uuid(),
 slug text not null unique check(slug ~ '^[a-z0-9][a-z0-9-]{2,62}$'),
 name text not null check(length(trim(name)) between 2 and 140),
 logo_url text,
 status text not null default 'pilot' check(status in ('pilot','active','suspended')),
 created_at timestamptz not null default now()
);

create table public.cnx_memberships (
 organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
 user_id uuid not null references auth.users(id) on delete cascade,
 role text not null default 'member' check(role in ('owner','admin','pastor','financeiro','member')),
 active boolean not null default true,
 joined_at timestamptz not null default now(),
 primary key (organization_id,user_id)
);
create index cnx_memberships_user_idx on public.cnx_memberships(user_id,active,organization_id);

create table public.cnx_org_modules (
 organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
 module_code text not null check(module_code in ('contagem','cafe','financeiro','escalas')),
 enabled boolean not null default false,
 pilot_until timestamptz,
 created_at timestamptz not null default now(),
 primary key(organization_id,module_code)
);

create table public.cnx_member_modules (
 organization_id uuid not null,
 user_id uuid not null,
 module_code text not null,
 access_level text not null check(access_level in ('view','edit','manage')),
 granted_at timestamptz not null default now(),
 primary key(organization_id,user_id,module_code),
 foreign key(organization_id,user_id) references public.cnx_memberships(organization_id,user_id) on delete cascade,
 foreign key(organization_id,module_code) references public.cnx_org_modules(organization_id,module_code) on delete restrict
);
create index cnx_member_modules_user_idx on public.cnx_member_modules(user_id,organization_id);

-- No donor names, political or religious affiliation beyond required organization membership.
create table public.cnx_attendance_events (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
 event_date date not null,
 title text not null check(length(trim(title)) between 2 and 100),
 adults integer not null default 0 check(adults between 0 and 100000),
 children integer not null default 0 check(children between 0 and 100000),
 visitors integer not null default 0 check(visitors between 0 and 100000),
 volunteers integer not null default 0 check(volunteers between 0 and 100000),
 notes text not null default '' check(length(notes)<=600),
 created_by uuid not null default auth.uid() references auth.users(id),
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now()
);
create index cnx_attendance_org_date_idx on public.cnx_attendance_events(organization_id,event_date desc);

create table public.cnx_invites (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
 email text not null check(email=lower(trim(email)) and length(email) between 5 and 254 and position('@' in email)>1),
 token_hash text not null unique check(token_hash ~ '^[0-9a-f]{64}$'),
 invite_role text not null default 'member' check(invite_role in ('admin','pastor','financeiro','member')),
 requested_module text check(requested_module in ('contagem','cafe','financeiro','escalas')),
 requested_access text not null default 'view' check(requested_access in ('view','edit','manage')),
 expires_at timestamptz not null default (now()+interval '7 days'),
 used_at timestamptz,
 created_by uuid not null default auth.uid() references auth.users(id),
 created_at timestamptz not null default now(),
 constraint cnx_invite_valid_expiry check(expires_at>created_at)
);
create index cnx_invites_org_idx on public.cnx_invites(organization_id,created_at desc);

create table public.cnx_audit_events (
 id bigint generated always as identity primary key,
 organization_id uuid not null references public.cnx_organizations(id) on delete restrict,
 actor_id uuid references auth.users(id) on delete set null,
 action text not null check(length(action) between 3 and 80),
 entity_id uuid,
 details jsonb not null default '{}'::jsonb,
 happened_at timestamptz not null default now()
);
create index cnx_audit_org_date_idx on public.cnx_audit_events(organization_id,happened_at desc);

-- These helpers only return rights belonging to auth.uid(), never user-supplied identity.
create function cnx_private.member_role(p_organization_id uuid)
returns text language sql stable security definer set search_path=''
as $$
 select m.role from public.cnx_memberships m
 where m.organization_id=p_organization_id and m.user_id=(select auth.uid())
   and m.active=true limit 1
$$;

create function cnx_private.can_use_module(p_org uuid,p_module text,p_required text default 'view')
returns boolean language sql stable security definer set search_path=''
as $$
 select exists(
   select 1
   from public.cnx_memberships m
   join public.cnx_member_modules g
      on g.organization_id=m.organization_id and g.user_id=m.user_id
   join public.cnx_org_modules l
      on l.organization_id=g.organization_id and l.module_code=g.module_code
   join public.cnx_organizations o on o.id=m.organization_id
   where m.organization_id=p_org and m.user_id=(select auth.uid()) and m.active
    and g.module_code=p_module and l.enabled and o.status<>'suspended'
    and (case g.access_level when 'view' then 1 when 'edit' then 2 when 'manage' then 3 else 0 end)
      >= (case p_required when 'view' then 1 when 'edit' then 2 when 'manage' then 3 else 999 end)
 )
$$;

revoke all on function cnx_private.member_role(uuid) from public,anon,authenticated;
revoke all on function cnx_private.can_use_module(uuid,text,text) from public,anon,authenticated;
grant execute on function cnx_private.member_role(uuid) to authenticated;
grant execute on function cnx_private.can_use_module(uuid,text,text) to authenticated;

-- Protect attendance identity and audit insert/update events.
create function cnx_private.audit_attendance()
returns trigger language plpgsql security definer set search_path=''
as $$
declare changes jsonb;
begin
 if tg_op='UPDATE' then
   if new.id<>old.id or new.organization_id<>old.organization_id or
      new.created_by<>old.created_by or new.created_at<>old.created_at
   then
      raise exception 'Immutable attendance identity';
   end if;
   new.updated_at:=now();
   changes:=jsonb_build_object('before',to_jsonb(old),'after',to_jsonb(new));
 else
   new.created_by:=(select auth.uid());
   new.created_at:=now();new.updated_at:=now();
   changes:=jsonb_build_object('after',to_jsonb(new));
 end if;
 insert into public.cnx_audit_events(organization_id,actor_id,action,entity_id,details)
 values(new.organization_id,(select auth.uid()),
    case when tg_op='INSERT' then 'attendance.created' else 'attendance.updated' end,
    new.id,changes);
 return new;
end $$;
create trigger cnx_attendance_audit_trg
 before insert or update on public.cnx_attendance_events
 for each row execute function cnx_private.audit_attendance();

revoke all on function cnx_private.audit_attendance() from public,anon,authenticated;

-- Exposed public tables are row-protected (default-deny). Anonymous users have no grants.
alter table public.cnx_organizations enable row level security;
alter table public.cnx_memberships enable row level security;
alter table public.cnx_org_modules enable row level security;
alter table public.cnx_member_modules enable row level security;
alter table public.cnx_attendance_events enable row level security;
alter table public.cnx_invites enable row level security;
alter table public.cnx_audit_events enable row level security;

revoke all on public.cnx_organizations,public.cnx_memberships,public.cnx_org_modules,
 public.cnx_member_modules,public.cnx_attendance_events,public.cnx_invites,
 public.cnx_audit_events from public,anon,authenticated;

grant select on public.cnx_organizations,public.cnx_memberships,public.cnx_org_modules,
 public.cnx_member_modules,public.cnx_attendance_events,public.cnx_invites,
 public.cnx_audit_events to authenticated;
grant update(name,logo_url) on public.cnx_organizations to authenticated;
grant insert on public.cnx_member_modules to authenticated;
grant update(access_level),delete on public.cnx_member_modules to authenticated;
grant insert,update on public.cnx_attendance_events to authenticated;
grant insert on public.cnx_invites to authenticated;

create policy cnx_org_read on public.cnx_organizations
 for select to authenticated using(cnx_private.member_role(id) is not null);
create policy cnx_org_change on public.cnx_organizations
 for update to authenticated using(cnx_private.member_role(id) in ('owner','admin'))
 with check(cnx_private.member_role(id) in ('owner','admin'));

create policy cnx_members_read on public.cnx_memberships
 for select to authenticated using(user_id=(select auth.uid()) or
   cnx_private.member_role(organization_id) in ('owner','admin'));

create policy cnx_license_read on public.cnx_org_modules
 for select to authenticated using(cnx_private.member_role(organization_id) is not null);

create policy cnx_grants_read on public.cnx_member_modules
 for select to authenticated using(
  user_id=(select auth.uid()) or cnx_private.member_role(organization_id) in ('owner','admin'));

create policy cnx_grants_insert on public.cnx_member_modules
 for insert to authenticated with check(
  cnx_private.member_role(organization_id) in ('owner','admin')
  and exists(select 1 from public.cnx_memberships m
    where m.organization_id=cnx_member_modules.organization_id
      and m.user_id=cnx_member_modules.user_id and m.active)
  and exists(select 1 from public.cnx_org_modules l
    where l.organization_id=cnx_member_modules.organization_id
      and l.module_code=cnx_member_modules.module_code and l.enabled)
 );
create policy cnx_grants_update on public.cnx_member_modules
 for update to authenticated using(
  cnx_private.member_role(organization_id) in ('owner','admin'))
 with check(cnx_private.member_role(organization_id) in ('owner','admin'));

create policy cnx_grants_delete on public.cnx_member_modules
 for delete to authenticated using(
  cnx_private.member_role(organization_id) in ('owner','admin'));

create policy cnx_attendance_read on public.cnx_attendance_events
 for select to authenticated using(
  cnx_private.can_use_module(organization_id,'contagem','view'));
create policy cnx_attendance_insert on public.cnx_attendance_events
 for insert to authenticated with check(
  created_by=(select auth.uid()) and
  cnx_private.can_use_module(organization_id,'contagem','edit'));
create policy cnx_attendance_update on public.cnx_attendance_events
 for update to authenticated using(
  cnx_private.can_use_module(organization_id,'contagem','edit'))
 with check(cnx_private.can_use_module(organization_id,'contagem','edit'));

create policy cnx_invites_read on public.cnx_invites
 for select to authenticated using(
  cnx_private.member_role(organization_id) in ('owner','admin'));
create policy cnx_invites_insert on public.cnx_invites
 for insert to authenticated with check(
  created_by=(select auth.uid()) and used_at is null and
  expires_at>now() and expires_at<=now()+interval '8 days' and
  cnx_private.member_role(organization_id) in ('owner','admin') and
  (invite_role<>'admin' or cnx_private.member_role(organization_id)='owner')
 );

create policy cnx_audit_read on public.cnx_audit_events
 for select to authenticated using(
  cnx_private.member_role(organization_id) in ('owner','admin'));


-- Only the trusted Edge Function, using its server-side service role, may accept invitations.
-- This function atomically binds a verified, authenticated email to one invitation.
create function public.cnx_accept_invite(p_token_hash text,p_user uuid)
returns uuid language plpgsql security definer set search_path=''
as $$
declare v_inv public.cnx_invites%rowtype;
        v_email text;
        v_confirmed timestamptz;
begin
 if length(p_token_hash)<>64 or p_token_hash !~ '^[0-9a-f]{64}$' then
   raise exception 'Invalid invitation';
 end if;
 select lower(email),email_confirmed_at into v_email,v_confirmed
 from auth.users where id=p_user;
 if v_email is null or v_confirmed is null then
   raise exception 'Email must be verified before accepting invitation';
 end if;
 select * into v_inv from public.cnx_invites
 where token_hash=p_token_hash and used_at is null and expires_at>now() for update;
 if not found or v_inv.email<>v_email then raise exception 'Invitation invalid or expired'; end if;
 if exists(select 1 from public.cnx_memberships m
   where m.organization_id=v_inv.organization_id and m.user_id=p_user)
 then raise exception 'Account is already associated with this organization'; end if;
 insert into public.cnx_memberships(organization_id,user_id,role,active)
 values(v_inv.organization_id,p_user,v_inv.invite_role,true);
 if v_inv.requested_module is not null then
   insert into public.cnx_member_modules(organization_id,user_id,module_code,access_level)
   select v_inv.organization_id,p_user,v_inv.requested_module,v_inv.requested_access
   from public.cnx_org_modules l where l.organization_id=v_inv.organization_id
     and l.module_code=v_inv.requested_module and l.enabled;
 end if;
 update public.cnx_invites set used_at=now() where id=v_inv.id;
 insert into public.cnx_audit_events(organization_id,actor_id,action,entity_id,details)
 values(v_inv.organization_id,p_user,'membership.invite_accepted',v_inv.id,
   jsonb_build_object('role',v_inv.invite_role,'module',v_inv.requested_module));
 return v_inv.organization_id;
end $$;
revoke all on function public.cnx_accept_invite(text,uuid) from public,anon,authenticated;
grant execute on function public.cnx_accept_invite(text,uuid) to service_role;


-- Audit changes to granted permissions; users cannot write directly to audit table.
create function cnx_private.audit_grants()
returns trigger language plpgsql security definer set search_path=''
as $BODY$
declare v_org uuid;
        v_user uuid;
        v_module text;
begin
 if tg_op='UPDATE' then
   if new.organization_id<>old.organization_id or new.user_id<>old.user_id or
      new.module_code<>old.module_code or new.granted_at<>old.granted_at
   then raise exception 'Permission identity cannot be changed'; end if;
 end if;
 if tg_op='DELETE' then
   v_org:=old.organization_id;v_user:=old.user_id;v_module:=old.module_code;
 else
   v_org:=new.organization_id;v_user:=new.user_id;v_module:=new.module_code;
 end if;
 insert into public.cnx_audit_events(organization_id,actor_id,action,details)
 values(v_org,(select auth.uid()),'permission.'||lower(tg_op),
   jsonb_build_object('target_user',v_user,'module',v_module,
    'before',case when tg_op='INSERT' then null else to_jsonb(old) end,
    'after',case when tg_op='DELETE' then null else to_jsonb(new) end));
 if tg_op='DELETE' then return old; end if;
 return new;
end $BODY$;
create trigger cnx_grants_audit_trg
 before insert or update or delete on public.cnx_member_modules
 for each row execute function cnx_private.audit_grants();
revoke all on function cnx_private.audit_grants() from public,anon,authenticated;

commit;