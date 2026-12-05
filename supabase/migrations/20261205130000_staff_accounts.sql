begin;
alter table public.portal_members add column is_staff boolean not null default false;
create table public.portal_staff(
 user_id uuid primary key references public.portal_members(user_id),
 display_name text not null check(length(display_name) between 1 and 120),
 role text not null check(role in ('management','legal','finance','sales_operations')),
 active boolean not null default true,revision integer not null default 1,
 updated_by uuid not null,updated_at timestamptz not null default now()
);
create table public.portal_staff_clients(
 staff_user_id uuid not null references public.portal_staff(user_id),client_user_id uuid not null references public.portal_members(user_id),
 active boolean not null default true,assigned_by uuid not null,assigned_at timestamptz not null default now(),
 primary key(staff_user_id,client_user_id),check(staff_user_id<>client_user_id)
);
create table public.portal_staff_reviews(
 id uuid primary key default gen_random_uuid(),client_user_id uuid not null references public.portal_members(user_id),actor uuid not null references public.portal_staff(user_id),
 category text not null check(category in ('legal','finance','sales_operations')),note text not null check(length(note) between 1 and 4000),created_at timestamptz not null default now()
);
create table portal_private.staff_audit(id bigint generated always as identity primary key,actor uuid,event text not null,subject uuid,at timestamptz not null default now());
create table portal_private.staff_invites(
 id uuid primary key default gen_random_uuid(),email text not null unique,display_name text not null,role text not null,
 language text not null check(language in ('nl','en','de','es','ar')),requested_by uuid not null,
 state text not null default 'pending' check(state in ('pending','processing','sent','failed')),lease uuid,leased_at timestamptz,
 user_id uuid,created_at timestamptz not null default now()
);
alter table public.portal_staff enable row level security;
alter table public.portal_staff_clients enable row level security;
alter table public.portal_staff_reviews enable row level security;
alter table portal_private.staff_audit enable row level security;
alter table portal_private.staff_invites enable row level security;
revoke all on public.portal_staff,public.portal_staff_clients,public.portal_staff_reviews,portal_private.staff_audit,portal_private.staff_invites from public,anon,authenticated,service_role;

-- Every employee requires personally enrolled MFA; existing administrator policy is retained.
create or replace function portal_private.session_mfa_allowed() returns boolean language sql stable security definer set search_path='' as $$
 select auth.uid() is not null and case
 when exists(select 1 from public.portal_members m where m.user_id=auth.uid() and m.is_staff)
 or (coalesce((select enforce_admin from portal_private.mfa_policy where singleton),false) and exists(select 1 from public.portal_members where user_id=auth.uid() and active and is_admin))
 or exists(select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified')
 then coalesce(auth.jwt()->>'aal'='aal2',false) and exists(select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified') else true end;
$$;
create or replace function portal_private.is_active() returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.is_active_before_mfa() and portal_private.session_mfa_allowed() and
 not exists(select 1 from public.portal_members m where m.user_id=auth.uid() and m.is_staff and not exists(select 1 from public.portal_staff s where s.user_id=m.user_id and s.active));
$$;
create or replace function public.my_portal_security() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare m public.portal_members;verified boolean;
begin
 if auth.uid() is null then raise exception 'Sign in required';end if;
 select * into m from public.portal_members where user_id=auth.uid();
 if not found or not m.active or (m.is_staff and not exists(select 1 from public.portal_staff where user_id=m.user_id and active)) then return jsonb_build_object('active',false,'allowed',false);end if;
 verified:=exists(select 1 from auth.mfa_factors where user_id=auth.uid() and status='verified');
 return jsonb_build_object('active',true,'admin',m.is_admin,'required',m.is_staff or (m.is_admin and coalesce((select enforce_admin from portal_private.mfa_policy where singleton),false)) or verified,'enrolled',verified,'allowed',portal_private.session_mfa_allowed());
end;$$;
create function portal_private.staff_client_allowed(p_client uuid,p_role text default null) returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.session_mfa_allowed() and portal_private.is_active() and
 (portal_private.is_admin() or exists(
  select 1 from public.portal_staff s join public.portal_staff_clients a on a.staff_user_id=s.user_id
  join public.portal_members c on c.user_id=a.client_user_id
  where s.user_id=auth.uid() and s.active and a.active and a.client_user_id=p_client and c.active and not c.is_admin and not c.is_staff
  and (p_role is null or s.role=p_role)
  and not exists(select 1 from public.portal_company_members cm join public.portal_companies co on co.id=cm.company_id where cm.user_id=c.user_id and co.access_state<>'active')
 ));
$$;
revoke all on function portal_private.staff_client_allowed(uuid,text) from public,anon,service_role;
grant execute on function portal_private.staff_client_allowed(uuid,text) to authenticated;
create function public.my_staff_context() returns jsonb language plpgsql stable security definer set search_path='' as $$
declare m public.portal_members;s public.portal_staff;
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_active() then raise exception 'Active account with MFA required';end if;
 select * into m from public.portal_members where user_id=auth.uid();select * into s from public.portal_staff where user_id=auth.uid() and active;
 return jsonb_build_object('is_staff',m.is_staff,'management',m.is_admin,'role',case when m.is_admin then 'management' else s.role end,'finance',m.is_admin or s.role='finance','legal',m.is_admin or s.role='legal','sales_operations',m.is_admin or s.role='sales_operations');
end;$$;
create function public.staff_directory() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Management with MFA required';end if;
 return jsonb_build_object(
 'staff',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'email',m.email,'name',coalesce(s.display_name,m.email),'role',coalesce(s.role,'management'),'active',m.active and coalesce(s.active,true),'revision',s.revision,'managed',s.user_id is not null) order by m.email) from public.portal_members m left join public.portal_staff s on s.user_id=m.user_id where m.is_staff or m.is_admin),'[]'::jsonb),
 'accounts',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'email',m.email) order by m.email) from public.portal_members m where not m.is_admin and not m.is_staff),'[]'::jsonb),
 'assignments',coalesce((select jsonb_agg(to_jsonb(a)) from public.portal_staff_clients a),'[]'::jsonb),
 'invitations',coalesce((select jsonb_agg(jsonb_build_object('email',i.email,'role',i.role,'state',i.state,'created_at',i.created_at) order by i.created_at desc) from portal_private.staff_invites i),'[]'::jsonb),
 'reviews',coalesce((select jsonb_agg(to_jsonb(v)) from (select r.id,r.category,r.note,r.created_at,m.email as employee,c.email as client from public.portal_staff_reviews r join public.portal_members m on m.user_id=r.actor join public.portal_members c on c.user_id=r.client_user_id order by r.created_at desc limit 50) v),'[]'::jsonb));
end;$$;
create function public.set_staff_role(p_user uuid,p_revision integer,p_name text,p_role text,p_active boolean,p_confirm boolean) returns void language plpgsql security definer set search_path='' as $$
declare m public.portal_members;s public.portal_staff;
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() or p_confirm is distinct from true then raise exception 'Management confirmation required';end if;
 if p_user=auth.uid() then raise exception 'You cannot change your own management access';end if;
 if p_role not in ('management','legal','finance','sales_operations') or p_active is null or length(trim(p_name)) not between 1 and 120 then raise exception 'Invalid employee details';end if;
 select * into m from public.portal_members where user_id=p_user for update;
 if not found or lower(m.email) !~ '^[^@]+@nexint\.eu$' then raise exception 'Use a Nexora business account';end if;
 if exists(select 1 from public.portal_company_members where user_id=p_user) then raise exception 'This account belongs to an external company; review the account first';end if;
 select * into s from public.portal_staff where user_id=p_user for update;
 if m.is_admin and s.user_id is null then raise exception 'Existing administrator access is protected';end if;
 if coalesce(s.revision,0) is distinct from p_revision then raise exception 'Employee changed; refresh first';end if;
 insert into public.portal_staff(user_id,display_name,role,active,updated_by) values(p_user,trim(p_name),p_role,p_active,auth.uid())
 on conflict(user_id) do update set display_name=excluded.display_name,role=excluded.role,active=excluded.active,revision=public.portal_staff.revision+1,updated_by=auth.uid(),updated_at=now();
 update public.portal_members set is_staff=true,is_admin=(p_role='management' and p_active),active=p_active where user_id=p_user;
 insert into portal_private.staff_audit(actor,event,subject) values(auth.uid(),'staff_role_or_status_changed',p_user);
end;$$;
create function public.assign_staff_client(p_staff uuid,p_client uuid,p_active boolean) returns void language plpgsql security definer set search_path='' as $$
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Management with MFA required';end if;
 if p_active is null or not exists(select 1 from public.portal_staff where user_id=p_staff and active) or not exists(select 1 from public.portal_members where user_id=p_client and active and not is_admin and not is_staff) then raise exception 'Select an active employee and external client';end if;
 insert into public.portal_staff_clients(staff_user_id,client_user_id,active,assigned_by) values(p_staff,p_client,p_active,auth.uid()) on conflict(staff_user_id,client_user_id) do update set active=excluded.active,assigned_by=auth.uid(),assigned_at=now();
 insert into portal_private.staff_audit(actor,event,subject) values(auth.uid(),'staff_client_assignment_changed',p_staff);
end;$$;
create function public.staff_client_directory() returns jsonb language plpgsql stable security definer set search_path='' as $$
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_active() then raise exception 'Active account with MFA required';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'email',m.email,'company',coalesce(c.details->>'B_COMPANY',m.email),'country',c.details->>'B_COUNTRY','registration',c.details->>'B_REGISTRATION') order by m.email)
 from public.portal_members m left join public.portal_company_members cm on cm.user_id=m.user_id left join public.portal_companies c on c.id=cm.company_id
 where m.active and not m.is_admin and not m.is_staff and portal_private.staff_client_allowed(m.user_id)),'[]'::jsonb);
end;$$;
create function public.staff_client_file(p_client uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare r text;result jsonb;
begin
 if not portal_private.staff_client_allowed(p_client) then raise exception 'Assigned client required';end if;
 select role into r from public.portal_staff where user_id=auth.uid() and active;
 select jsonb_build_object('email',email) into result from public.portal_members where user_id=p_client;
 result:=result||jsonb_build_object('requests',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'reference',q.reference,'status',q.status,'revision',q.revision,'transaction',q.transaction) order by q.created_at desc) from public.portal_quote_requests q where q.recipient=p_client),'[]'::jsonb),
 'reviews',coalesce((select jsonb_agg(jsonb_build_object('category',v.category,'note',v.note,'at',v.created_at) order by v.created_at desc) from public.portal_staff_reviews v where v.client_user_id=p_client and (portal_private.is_admin() or v.category=r)),'[]'::jsonb));
 if r in ('legal','finance') or portal_private.is_admin() then
  result:=result||jsonb_build_object('agreements',coalesce((select jsonb_agg(v) from (
   select jsonb_build_object('kind','spa','id',a.id,'reference',a.transaction_code,'status',a.status,'data',a.data) v from public.spa_agreements a where a.recipient=p_client
   union all select jsonb_build_object('kind','fco','id',a.id,'reference',a.transaction_code,'status',a.status,'data',a.data) from public.fco_agreements a where a.recipient=p_client
   union all select jsonb_build_object('kind','jv','id',a.id,'reference',a.transaction_code,'status',a.status,'data',a.data) from public.jv_agreements a where a.recipient=p_client and (r='legal' or portal_private.is_admin())
   union all select jsonb_build_object('kind','commission','id',a.id,'reference',a.transaction_code,'status',a.status,'data',a.data) from public.commission_agreements a where coalesce(a.client_user_id,a.recipient)=p_client
  ) q),'[]'::jsonb));
 end if;return result;
end;$$;
create function public.staff_add_review(p_client uuid,p_note text) returns void language plpgsql security definer set search_path='' as $$
declare r text;
begin
 if not portal_private.staff_client_allowed(p_client) then raise exception 'Assigned client required';end if;
 select role into r from public.portal_staff where user_id=auth.uid() and active;
 if r not in ('legal','finance','sales_operations') or length(trim(p_note)) not between 1 and 4000 then raise exception 'Valid employee review required';end if;
 insert into public.portal_staff_reviews(client_user_id,actor,category,note) values(p_client,auth.uid(),r,trim(p_note));
 insert into portal_private.staff_audit(actor,event,subject) values(auth.uid(),'staff_review_added',p_client);
end;$$;
create function public.staff_update_request(p_id uuid,p_revision integer,p_status text) returns void language plpgsql security definer set search_path='' as $$
declare q public.portal_quote_requests;
begin
 select * into q from public.portal_quote_requests where id=p_id for update;
 if not found or not portal_private.staff_client_allowed(q.recipient,'sales_operations') or q.revision<>p_revision then raise exception 'Assigned current request required';end if;
 if p_status not in ('in_review','information_required','closed') then raise exception 'Commercial offers require Management approval';end if;
 update public.portal_quote_requests set status=p_status,revision=revision+1,updated_at=now() where id=q.id;
 insert into portal_private.staff_audit(actor,event,subject) values(auth.uid(),'staff_request_status_changed',q.id);
end;$$;
-- Finance uses only assigned sandbox records; no live payment or release capability is added.
do $patch$declare body text;name text;signature text;old_guard text:='if not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception ''Administrator with MFA required'';end if;';new_guard text;
begin
 foreach name in array array['save','share','claim'] loop
 signature:=case when name='save' then 'public.save_escrow_sandbox(uuid,integer,jsonb)' else 'public.'||name||'_escrow_sandbox(uuid,integer)' end;
 body:=pg_get_functiondef(signature::regprocedure);if position(old_guard in body)=0 then raise exception 'Escrow guard changed: %',signature;end if;
 new_guard:=case when name='save' then 'if not portal_private.staff_client_allowed((p_data->>''recipient'')::uuid,''finance'') or (p_id is not null and not exists(select 1 from public.portal_escrow_sandbox where id=p_id and portal_private.staff_client_allowed(recipient,''finance''))) then raise exception ''Assigned Finance access required'';end if;'
 else 'if not exists(select 1 from public.portal_escrow_sandbox where id=p_id and portal_private.staff_client_allowed(recipient,''finance'')) then raise exception ''Assigned Finance access required'';end if;' end;
 if name='save' then body:=replace(body,'and active and not is_admin)','and active and not is_admin and not is_staff)');end if;
 execute replace(body,old_guard,new_guard);
 end loop;
end;$patch$;
drop policy escrow_sandbox_read on public.portal_escrow_sandbox;
create policy escrow_sandbox_read on public.portal_escrow_sandbox for select to authenticated using(
 (select portal_private.session_mfa_allowed()) and ((select portal_private.is_admin()) or portal_private.staff_client_allowed(recipient,'finance') or ((select portal_private.is_active()) and recipient=(select auth.uid()) and shared_at is not null))
);
-- Service-only provisioning follows an explicit, MFA-protected Management request.
create function public.request_staff_invite(p_email text,p_name text,p_role text,p_language text,p_confirm boolean) returns uuid language plpgsql security definer set search_path='' as $$
declare i portal_private.staff_invites;e text:=lower(trim(p_email));
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() or p_confirm is distinct from true then raise exception 'Management confirmation required';end if;
 if e !~ '^[^[:space:]@]+@nexint\.eu$' or length(e)>254 or length(trim(p_name)) not between 1 and 120 or p_role not in ('management','legal','finance','sales_operations') or p_language not in ('nl','en','de','es','ar') then raise exception 'Invalid employee invitation';end if;
 if exists(select 1 from public.portal_members where lower(email)=e) then raise exception 'Account already exists; use existing employee account';end if;
 insert into portal_private.staff_invites(email,display_name,role,language,requested_by) values(e,trim(p_name),p_role,p_language,auth.uid()) on conflict(email) do nothing;
 select * into i from portal_private.staff_invites where email=e for update;
 if i.state='sent' or i.role<>p_role or i.display_name<>trim(p_name) or i.language<>p_language then raise exception 'Invitation exists; review before retrying';end if;
 insert into portal_private.staff_audit(actor,event,subject) values(auth.uid(),'staff_invitation_requested',i.id);return i.id;
end;$$;
create function public.claim_staff_invite(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare i portal_private.staff_invites;u uuid;
begin
 if auth.role() is distinct from 'service_role' then raise exception 'Server required';end if;
 update portal_private.staff_invites set state='processing',lease=gen_random_uuid(),leased_at=now() where id=p_id and (state in ('pending','failed') or (state='processing' and leased_at<now()-interval '10 minutes')) and exists(select 1 from public.portal_members m where m.user_id=requested_by and m.active and m.is_admin) returning * into i;
 if not found then raise exception 'Invitation already processing or unavailable';end if;
 select id into u from auth.users where lower(email)=i.email and raw_user_meta_data->>'nexora_staff_invite'=i.id::text;
 return to_jsonb(i)||jsonb_build_object('invitee',u);
end;$$;
create function public.finish_staff_invite(p_id uuid,p_lease uuid,p_user uuid) returns void language plpgsql security definer set search_path='' as $$
declare i portal_private.staff_invites;
begin
 if auth.role() is distinct from 'service_role' then raise exception 'Server required';end if;
 select * into i from portal_private.staff_invites where id=p_id and lease=p_lease and state='processing' for update;
 if not found or not exists(select 1 from public.portal_members where user_id=i.requested_by and active and is_admin) then raise exception 'Valid invitation approval required';end if;
 if not exists(select 1 from auth.users where id=p_user and lower(email)=i.email and raw_user_meta_data->>'nexora_staff_invite'=i.id::text) or exists(select 1 from public.portal_company_members where user_id=p_user) then raise exception 'Invitation identity mismatch';end if;
 if exists(select 1 from public.portal_members where user_id=p_user and (is_admin or is_staff)) then raise exception 'Account already provisioned';end if;
 insert into public.portal_members(user_id,email,active,is_admin,is_staff) values(p_user,i.email,true,i.role='management',true) on conflict(user_id) do update set active=true,is_admin=i.role='management',is_staff=true;
 insert into public.portal_staff(user_id,display_name,role,updated_by) values(p_user,i.display_name,i.role,i.requested_by);
 update portal_private.staff_invites set state='sent',user_id=p_user where id=i.id;
 insert into portal_private.staff_audit(actor,event,subject) values(i.requested_by,'staff_invitation_provisioned',p_user);
end;$$;
create function public.fail_staff_invite(p_id uuid,p_lease uuid) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.role() is distinct from 'service_role' then raise exception 'Server required';end if;
 update portal_private.staff_invites set state='failed' where id=p_id and lease=p_lease and state='processing';
end;$$;
revoke all on function public.my_staff_context(),public.staff_directory(),public.set_staff_role(uuid,integer,text,text,boolean,boolean),public.assign_staff_client(uuid,uuid,boolean),public.staff_client_directory(),public.staff_client_file(uuid),public.staff_add_review(uuid,text),public.staff_update_request(uuid,integer,text),public.request_staff_invite(text,text,text,text,boolean) from public,anon,service_role;
grant execute on function public.my_staff_context(),public.staff_directory(),public.set_staff_role(uuid,integer,text,text,boolean,boolean),public.assign_staff_client(uuid,uuid,boolean),public.staff_client_directory(),public.staff_client_file(uuid),public.staff_add_review(uuid,text),public.staff_update_request(uuid,integer,text),public.request_staff_invite(text,text,text,text,boolean) to authenticated;
revoke all on function public.claim_staff_invite(uuid),public.finish_staff_invite(uuid,uuid,uuid),public.fail_staff_invite(uuid,uuid) from public,anon,authenticated;
grant execute on function public.claim_staff_invite(uuid),public.finish_staff_invite(uuid,uuid,uuid),public.fail_staff_invite(uuid,uuid) to service_role;
commit;
