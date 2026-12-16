begin;
create table public.cn_platform_admins (
 user_id uuid primary key references auth.users(id) on delete cascade,
 created_at timestamptz not null default now()
);
alter table public.cn_platform_admins enable row level security;
revoke all on public.cn_platform_admins from public, anon, authenticated;
grant select on public.cn_platform_admins to authenticated;
create policy cn_admin_self on public.cn_platform_admins for select to authenticated using (user_id = (select auth.uid()));
create table public.cn_module_catalog (
 module_key text primary key check (module_key ~ '^[a-z][a-z0-9_]{1,39}$'),
 name text not null,
 enforcement_ready boolean not null default false
);
alter table public.cn_module_catalog enable row level security;
revoke all on public.cn_module_catalog from public, anon, authenticated;
grant select on public.cn_module_catalog to authenticated;
create policy cn_catalog_admin on public.cn_module_catalog for select to authenticated using (exists(select 1 from public.cn_platform_admins where user_id=(select auth.uid())));
insert into public.cn_module_catalog(module_key,name,enforcement_ready) values
 ('contagem','Contagem de cultos',false),('cafe','Gestão de Café',false),('financeiro','Financeiro e Dízimos',false),('escalas','Escalas e Equipas',false),('consolidacao','Consolidação e Acolhimento',true);
create table public.cn_module_audit (
 id bigint generated always as identity primary key,
 organization_id uuid not null references public.cn_organizations(id) on delete restrict,
 module_key text not null, previous_enabled boolean, enabled boolean not null,
 actor_id uuid, changed_at timestamptz not null default now()
);
alter table public.cn_module_audit enable row level security;
revoke all on public.cn_module_audit from public, anon, authenticated;
grant select on public.cn_module_audit to authenticated;
create policy cn_audit_admin on public.cn_module_audit for select to authenticated using (exists(select 1 from public.cn_platform_admins where user_id=(select auth.uid())));
grant select on public.cn_organizations,public.cn_module_entitlements to authenticated;
grant insert (organization_id,module_key,enabled),update(enabled) on public.cn_module_entitlements to authenticated;
create policy cn_platform_org_select on public.cn_organizations for select to authenticated using (exists(select 1 from public.cn_platform_admins where user_id=(select auth.uid())));
create policy cn_platform_entitlement_select on public.cn_module_entitlements for select to authenticated using (exists(select 1 from public.cn_platform_admins where user_id=(select auth.uid())));
create policy cn_platform_entitlement_insert on public.cn_module_entitlements for insert to authenticated with check (
 exists(select 1 from public.cn_platform_admins where user_id=(select auth.uid()))
 and exists(select 1 from public.cn_module_catalog c where c.module_key=cn_module_entitlements.module_key and c.enforcement_ready)
);
create policy cn_platform_entitlement_update on public.cn_module_entitlements for update to authenticated using (
 exists(select 1 from public.cn_platform_admins where user_id=(select auth.uid()))
 and exists(select 1 from public.cn_module_catalog c where c.module_key=cn_module_entitlements.module_key and c.enforcement_ready)
) with check (
 exists(select 1 from public.cn_platform_admins where user_id=(select auth.uid()))
 and exists(select 1 from public.cn_module_catalog c where c.module_key=cn_module_entitlements.module_key and c.enforcement_ready)
);
create schema if not exists cn_admin_private;
revoke all on schema cn_admin_private from public, anon, authenticated;
create function cn_admin_private.audit_entitlement() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if tg_op='UPDATE' then
   if new.enabled is not distinct from old.enabled then return new; end if;
   insert into public.cn_module_audit(organization_id,module_key,previous_enabled,enabled,actor_id)
   values(new.organization_id,new.module_key,old.enabled,new.enabled,auth.uid());
 else
   insert into public.cn_module_audit(organization_id,module_key,previous_enabled,enabled,actor_id)
   values(new.organization_id,new.module_key,null,new.enabled,auth.uid());
 end if;
 return new;
end $$;
revoke all on function cn_admin_private.audit_entitlement() from public, anon, authenticated;
create trigger cn_audit_entitlement_change after insert or update of enabled on public.cn_module_entitlements
 for each row execute function cn_admin_private.audit_entitlement();
create function cn_admin_private.stamp_entitlement() returns trigger language plpgsql security invoker set search_path='' as $tag$
begin
 if new.enabled is distinct from old.enabled then new.updated_at=now(); end if;
 return new;
end $tag$;
revoke all on function cn_admin_private.stamp_entitlement() from public, anon, authenticated;
create trigger cn_stamp_entitlement before update of enabled on public.cn_module_entitlements
 for each row execute function cn_admin_private.stamp_entitlement();
commit;
