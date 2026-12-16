begin;
-- Extension of the existing CultoNexo database, no licences enabled automatically.
create schema if not exists cn_consol_private;
revoke all on schema cn_consol_private from public,anon,authenticated;
grant usage on schema cn_consol_private to authenticated,anon;
create function cn_consol_private.is_coordinator(org uuid) returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and exists(select 1 from public.cn_module_members m join public.cn_module_entitlements e using(organization_id,module_key) where m.organization_id=org and m.module_key='consolidacao' and m.user_id=auth.uid() and m.active and m.role='coordinator' and e.enabled)
$$;
revoke all on function cn_consol_private.is_coordinator(uuid) from public,anon;
grant execute on function cn_consol_private.is_coordinator(uuid) to authenticated;
create policy cn_consolidation_roster on public.cn_module_members for select to authenticated using(module_key='consolidacao' and cn_consol_private.is_coordinator(organization_id));
create policy cn_consolidation_org_read on public.cn_organizations for select to authenticated using(exists(select 1 from public.cn_module_members m join public.cn_module_entitlements e using(organization_id,module_key) where m.organization_id=cn_organizations.id and m.module_key='consolidacao' and m.user_id=auth.uid() and m.active and e.enabled));
alter table public.cn_consolidation_people add column next_contact_at timestamptz;
grant update(next_contact_at) on public.cn_consolidation_people to authenticated;
-- A QR link is a revocable public intake capability, not a credential to read records.
create table public.cn_consolidation_intake (
 organization_id uuid primary key references public.cn_organizations(id) on delete restrict,
 token uuid unique not null default gen_random_uuid(),
 privacy_notice text not null check(length(trim(privacy_notice)) between 30 and 3000),
 active boolean not null default false,
 window_start timestamptz not null default now(),
 window_count int not null default 0
);
alter table public.cn_consolidation_intake enable row level security;
revoke all on public.cn_consolidation_intake from public,anon,authenticated;
grant select(organization_id,token,privacy_notice,active) on public.cn_consolidation_intake to authenticated;
grant insert(organization_id,privacy_notice,active),update(privacy_notice,active) on public.cn_consolidation_intake to authenticated;
create policy cn_intake_read on public.cn_consolidation_intake for select to authenticated using(cn_consol_private.is_coordinator(organization_id));
create policy cn_intake_insert on public.cn_consolidation_intake for insert to authenticated with check(cn_consol_private.is_coordinator(organization_id));
create policy cn_intake_update on public.cn_consolidation_intake for update to authenticated using(cn_consol_private.is_coordinator(organization_id)) with check(cn_consol_private.is_coordinator(organization_id));
create function cn_consol_private.intake_info(p_token uuid) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('church',o.name,'privacy_notice',i.privacy_notice) from public.cn_consolidation_intake i join public.cn_organizations o on o.id=i.organization_id join public.cn_module_entitlements e on e.organization_id=i.organization_id and e.module_key='consolidacao' where i.token=p_token and i.active and e.enabled
$$;
create function cn_consol_private.intake_submit(p_token uuid,p_name text,p_phone text,p_address text,p_reason text,p_baptism boolean,p_other_church boolean,p_consent boolean,p_notice text) returns boolean language plpgsql security definer set search_path='' as $$
declare target uuid; saved_notice text;
begin
 if p_consent is distinct from true or length(trim(coalesce(p_name,''))) not between 2 and 120 or coalesce(p_phone,'') !~ '^\+[1-9][0-9]{7,14}$' or length(coalesce(p_address,''))>200 or p_reason is null or p_reason not in ('first_visit','accepted_jesus','reconciliation','wants_church','wants_followup') then raise exception 'Invalid form';end if;
 -- Atomic per-church rate limit: 30 accepted registrations per rolling 10-minute window.
 update public.cn_consolidation_intake i set window_start=case when i.window_start<now()-interval '10 minutes' then now() else i.window_start end,window_count=case when i.window_start<now()-interval '10 minutes' then 1 else i.window_count+1 end where i.token=p_token and i.active and (i.window_count<30 or i.window_start<now()-interval '10 minutes') and exists(select 1 from public.cn_module_entitlements e where e.organization_id=i.organization_id and e.module_key='consolidacao' and e.enabled) returning organization_id,privacy_notice into target,saved_notice;
 if target is null or saved_notice is distinct from p_notice then return false;end if;
 insert into public.cn_consolidation_people(organization_id,name,phone,address,reason,baptism,other_church,consent_at,consent_version) values(target,trim(p_name),p_phone,nullif(trim(p_address),''),p_reason,p_baptism,p_other_church,now(),saved_notice);
 return true;
end $$;
revoke all on function cn_consol_private.intake_info(uuid),cn_consol_private.intake_submit(uuid,text,text,text,text,boolean,boolean,boolean,text) from public;
grant execute on function cn_consol_private.intake_info(uuid),cn_consol_private.intake_submit(uuid,text,text,text,text,boolean,boolean,boolean,text) to anon,authenticated;
create function public.cn_intake_info(p_token uuid) returns jsonb language sql stable security invoker set search_path='' as $$select cn_consol_private.intake_info(p_token)$$;
create function public.cn_intake_submit(p_token uuid,p_name text,p_phone text,p_address text,p_reason text,p_baptism boolean,p_other_church boolean,p_consent boolean,p_notice text) returns boolean language sql security invoker set search_path='' as $$select cn_consol_private.intake_submit(p_token,p_name,p_phone,p_address,p_reason,p_baptism,p_other_church,p_consent,p_notice)$$;
revoke all on function public.cn_intake_info(uuid),public.cn_intake_submit(uuid,text,text,text,text,boolean,boolean,boolean,text) from public;
grant execute on function public.cn_intake_info(uuid),public.cn_intake_submit(uuid,text,text,text,text,boolean,boolean,boolean,text) to anon,authenticated;
commit;
