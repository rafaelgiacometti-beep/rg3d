begin;
-- Optional small portraits are isolated from the main listing. JPEG only, 120 KB maximum.
create table public.cn_consolidation_portraits (
 organization_id uuid not null,
 person_id uuid not null,
 jpeg_base64 text not null check(length(jpeg_base64) between 8 and 160000 and jpeg_base64 ~ '^[A-Za-z0-9+/]+={0,2}$' and left(jpeg_base64,4)='/9j/'),
 consent_at timestamptz not null default now(),
 recorded_by uuid not null default auth.uid() references auth.users(id) on delete restrict,
 primary key(organization_id,person_id),
 foreign key(organization_id,person_id) references public.cn_consolidation_people(organization_id,id) on delete cascade
);
alter table public.cn_consolidation_portraits enable row level security;
revoke all on public.cn_consolidation_portraits from public,anon,authenticated;
grant select on public.cn_consolidation_portraits to authenticated;
grant insert(organization_id,person_id,jpeg_base64),update(jpeg_base64),delete on public.cn_consolidation_portraits to authenticated;
create policy cn_portrait_read on public.cn_consolidation_portraits for select to authenticated using(exists(select 1 from public.cn_consolidation_people p where p.organization_id=cn_consolidation_portraits.organization_id and p.id=cn_consolidation_portraits.person_id and p.contact_allowed));
create policy cn_portrait_insert on public.cn_consolidation_portraits for insert to authenticated with check(cn_consol_private.is_coordinator(organization_id) and recorded_by=auth.uid() and exists(select 1 from public.cn_consolidation_people p where p.organization_id=cn_consolidation_portraits.organization_id and p.id=cn_consolidation_portraits.person_id and p.contact_allowed));
create policy cn_portrait_update on public.cn_consolidation_portraits for update to authenticated using(cn_consol_private.is_coordinator(organization_id)) with check(cn_consol_private.is_coordinator(organization_id) and recorded_by=auth.uid() and exists(select 1 from public.cn_consolidation_people p where p.organization_id=cn_consolidation_portraits.organization_id and p.id=cn_consolidation_portraits.person_id and p.contact_allowed));
create policy cn_portrait_delete on public.cn_consolidation_portraits for delete to authenticated using(cn_consol_private.is_coordinator(organization_id));
create function cn_consol_private.stamp_portrait() returns trigger language plpgsql security invoker set search_path='' as $$
begin new.recorded_by=auth.uid();new.consent_at=now();return new;end $$;
revoke all on function cn_consol_private.stamp_portrait() from public,anon,authenticated;
create trigger cn_portrait_stamp before insert or update on public.cn_consolidation_portraits for each row execute function cn_consol_private.stamp_portrait();

-- QR rotation invalidates every old printed link immediately.
create function cn_consol_private.rotate_intake(p_org uuid) returns uuid language plpgsql security definer set search_path='' as $$
declare new_token uuid;
begin
 if auth.uid() is null or not cn_consol_private.is_coordinator(p_org) then raise exception 'Access denied';end if;
 update public.cn_consolidation_intake set token=gen_random_uuid(),window_start=now(),window_count=0 where organization_id=p_org returning token into new_token;
 return new_token;
end $$;
revoke all on function cn_consol_private.rotate_intake(uuid) from public,anon;
grant execute on function cn_consol_private.rotate_intake(uuid) to authenticated;
create function public.cn_rotate_intake(p_org uuid) returns uuid language sql security invoker set search_path='' as $$select cn_consol_private.rotate_intake(p_org)$$;
revoke all on function public.cn_rotate_intake(uuid) from public,anon;
grant execute on function public.cn_rotate_intake(uuid) to authenticated;

-- Permanent erasure for a verified rights request; no names or contact data in the erasure log.
create table public.cn_consolidation_erasure_log (
 id uuid primary key default gen_random_uuid(),
 organization_id uuid not null references public.cn_organizations(id) on delete restrict,
 actor_id uuid not null references auth.users(id) on delete restrict,
 erased_at timestamptz not null default now()
);
alter table public.cn_consolidation_erasure_log enable row level security;
revoke all on public.cn_consolidation_erasure_log from public,anon,authenticated;
grant select on public.cn_consolidation_erasure_log to authenticated;
create policy cn_erasure_read on public.cn_consolidation_erasure_log for select to authenticated using(cn_consol_private.is_coordinator(organization_id));
create function cn_consol_private.erase_person(p_org uuid,p_person uuid) returns boolean language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or not cn_consol_private.is_coordinator(p_org) then raise exception 'Access denied';end if;
 perform 1 from public.cn_consolidation_people where organization_id=p_org and id=p_person for update;
 if not found then return false;end if;
 delete from public.cn_consolidation_events where organization_id=p_org and person_id=p_person;
 delete from public.cn_consolidation_people where organization_id=p_org and id=p_person;
 insert into public.cn_consolidation_erasure_log(organization_id,actor_id) values(p_org,auth.uid());
 return true;
end $$;
revoke all on function cn_consol_private.erase_person(uuid,uuid) from public,anon;
grant execute on function cn_consol_private.erase_person(uuid,uuid) to authenticated;
create function public.cn_erase_consolidation_person(p_org uuid,p_person uuid) returns boolean language sql security invoker set search_path='' as $$select cn_consol_private.erase_person(p_org,p_person)$$;
revoke all on function public.cn_erase_consolidation_person(uuid,uuid) from public,anon;
grant execute on function public.cn_erase_consolidation_person(uuid,uuid) to authenticated;
create function cn_consol_private.clear_portrait_on_withdrawal() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if old.contact_allowed and not new.contact_allowed then
  delete from public.cn_consolidation_portraits where organization_id=new.organization_id and person_id=new.id;
 end if;
 return new;
end $$;
revoke all on function cn_consol_private.clear_portrait_on_withdrawal() from public,anon,authenticated;
create trigger cn_consol_clear_portrait after update of contact_allowed on public.cn_consolidation_people for each row execute function cn_consol_private.clear_portrait_on_withdrawal();
commit;