begin;
-- Only a platform administrator may grant an existing, verified login access to a church module.
create function cn_consol_private.manage_member(p_org uuid,p_email text,p_name text,p_role text,p_active boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare target uuid;
begin
 if auth.uid() is null or not exists(select 1 from public.cn_platform_admins where user_id=auth.uid()) then raise exception 'Access denied';end if;
 if p_active is null or p_role is null or p_role not in ('coordinator','member') or length(trim(coalesce(p_name,''))) not between 1 and 120 then raise exception 'Invalid member';end if;
 select id into target from auth.users where lower(email)=lower(trim(p_email)) and email_confirmed_at is not null;
 if target is null then return false;end if;
 if not exists(select 1 from public.cn_module_entitlements where organization_id=p_org and module_key='consolidacao') then return false;end if;
 insert into public.cn_module_members(organization_id,module_key,user_id,display_name,role,active) values(p_org,'consolidacao',target,trim(p_name),p_role,p_active)
 on conflict(organization_id,module_key,user_id) do update set display_name=excluded.display_name,role=excluded.role,active=excluded.active;
 return true;
end $$;
revoke all on function cn_consol_private.manage_member(uuid,text,text,text,boolean) from public,anon;
grant execute on function cn_consol_private.manage_member(uuid,text,text,text,boolean) to authenticated;
create function public.cn_manage_consolidation_member(p_org uuid,p_email text,p_name text,p_role text,p_active boolean) returns boolean language sql security invoker set search_path='' as $$select cn_consol_private.manage_member(p_org,p_email,p_name,p_role,p_active)$$;
revoke all on function public.cn_manage_consolidation_member(uuid,text,text,text,boolean) from public,anon;
grant execute on function public.cn_manage_consolidation_member(uuid,text,text,text,boolean) to authenticated;
create policy cn_consolidation_admin_roster on public.cn_module_members for select to authenticated using(module_key='consolidacao' and exists(select 1 from public.cn_platform_admins a where a.user_id=auth.uid()));
-- A declared withdrawal immediately prevents further contact, even from a member's account.
create function cn_consol_private.apply_contact_result() returns trigger language plpgsql security definer set search_path='' as $$
begin
 if auth.uid() is null or new.actor_id is distinct from auth.uid() then raise exception 'Access denied';end if;
 if new.kind='declared_result' and new.result='declined' then
 update public.cn_consolidation_people set contact_allowed=false,status='no_contact' where organization_id=new.organization_id and id=new.person_id;
 end if;
 return new;
end $$;
revoke all on function cn_consol_private.apply_contact_result() from public,anon,authenticated;
create trigger cn_consol_apply_result after insert on public.cn_consolidation_events for each row execute function cn_consol_private.apply_contact_result();
-- A coordinator cannot reactivate a withdrawn contact without a separate, verified consent procedure.
create function cn_consol_private.prevent_reconsent() returns trigger language plpgsql security invoker set search_path='' as $$
begin
 if not old.contact_allowed and (new.contact_allowed or new.status<>'no_contact') then raise exception 'New consent must be recorded before reactivation';end if;
 if not new.contact_allowed or new.status='no_contact' then new.contact_allowed=false;new.status='no_contact';end if;
 return new;
end $$;
revoke all on function cn_consol_private.prevent_reconsent() from public,anon,authenticated;
create trigger cn_consol_prevent_reconsent before update on public.cn_consolidation_people for each row execute function cn_consol_private.prevent_reconsent();
commit;