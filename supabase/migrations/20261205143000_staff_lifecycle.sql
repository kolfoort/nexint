begin;
alter table public.portal_staff add column archived_at timestamptz;
create or replace function public.staff_directory() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Management with MFA required';end if;
 return jsonb_build_object(
 'staff',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'email',m.email,'name',coalesce(s.display_name,m.email),'role',coalesce(s.role,'management'),'active',m.active and coalesce(s.active,true),'revision',s.revision,'managed',s.user_id is not null,'archived_at',s.archived_at) order by m.email) from public.portal_members m left join public.portal_staff s on s.user_id=m.user_id where m.is_staff or m.is_admin),'[]'::jsonb),
 'accounts',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'email',m.email) order by m.email) from public.portal_members m where not m.is_admin and not m.is_staff),'[]'::jsonb),
 'assignments',coalesce((select jsonb_agg(to_jsonb(a)) from public.portal_staff_clients a),'[]'::jsonb),
 'invitations',coalesce((select jsonb_agg(jsonb_build_object('email',i.email,'role',i.role,'state',i.state,'created_at',i.created_at) order by i.created_at desc) from portal_private.staff_invites i),'[]'::jsonb),
 'reviews',coalesce((select jsonb_agg(to_jsonb(v)) from (select r.id,r.category,r.note,r.created_at,m.email as employee,c.email as client from public.portal_staff_reviews r join public.portal_members m on m.user_id=r.actor join public.portal_members c on c.user_id=r.client_user_id order by r.created_at desc limit 50) v),'[]'::jsonb));
end;$$;

create function public.archive_staff(p_user uuid,p_revision integer) returns void language plpgsql security definer set search_path='' as $$
declare s public.portal_staff;
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Management with MFA required';end if;
 if p_user=auth.uid() then raise exception 'You cannot remove your own management account';end if;
 select * into s from public.portal_staff where user_id=p_user for update;
 if not found or s.archived_at is not null or s.revision<>p_revision then raise exception 'Employee changed; refresh first';end if;
 update public.portal_staff set active=false,archived_at=now(),revision=revision+1,updated_by=auth.uid(),updated_at=now() where user_id=p_user;
 update public.portal_members set active=false,is_admin=false where user_id=p_user;
 update public.portal_staff_clients set active=false where staff_user_id=p_user;
 insert into portal_private.staff_audit(actor,event,subject) values(auth.uid(),'staff_archived',p_user);
end;$$;
create function public.restore_staff(p_user uuid,p_revision integer,p_confirm boolean) returns void language plpgsql security definer set search_path='' as $$
declare s public.portal_staff;
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() or p_confirm is distinct from true then raise exception 'Management confirmation required';end if;
 if p_user=auth.uid() then raise exception 'Own management access is protected';end if;
 select * into s from public.portal_staff where user_id=p_user for update;
 if not found or s.archived_at is null or s.revision<>p_revision then raise exception 'Employee changed; refresh first';end if;
 update public.portal_staff set active=true,archived_at=null,revision=revision+1,updated_by=auth.uid(),updated_at=now() where user_id=p_user;
 update public.portal_members set active=true,is_admin=(s.role='management') where user_id=p_user;
 insert into portal_private.staff_audit(actor,event,subject) values(auth.uid(),'staff_restored_without_assignments',p_user);
end;$$;
-- Editing a removed employee must not reactivate it implicitly.
do $patch$declare body text;anchor text:='if m.is_admin and s.user_id is null then';begin
 body:=pg_get_functiondef('public.set_staff_role(uuid,integer,text,text,boolean,boolean)'::regprocedure);
 if position(anchor in body)=0 then raise exception 'Staff role guard changed';end if;
 execute replace(body,anchor,'if s.archived_at is not null then raise exception ''Restore removed employee first'';end if; '||anchor);
end;$patch$;
revoke all on function public.archive_staff(uuid,integer),public.restore_staff(uuid,integer,boolean) from public,anon,service_role;
grant execute on function public.archive_staff(uuid,integer),public.restore_staff(uuid,integer,boolean) to authenticated;
commit;
