begin;
-- Explicit shared-info delegation. Personal mailboxes can never be delegated here.
create table portal_private.inbox_shared_delegates(
 mailbox text not null references public.portal_inbox_mailboxes(address) check(mailbox='info@nexint.eu'),
 user_id uuid not null references public.portal_members(user_id),active boolean not null default true,
 created_at timestamptz not null default now(),primary key(mailbox,user_id)
);
alter table portal_private.inbox_shared_delegates enable row level security;
revoke all on portal_private.inbox_shared_delegates from public,anon,authenticated,service_role;
create function portal_private.inbox_actor_operates_mailbox(p_mailbox text,p_actor uuid) returns boolean language sql stable security definer set search_path='' as $$
 select exists(select 1 from public.portal_inbox_mailboxes b join public.portal_members m on m.user_id=p_actor
 where b.address=p_mailbox and m.active and m.is_admin
 and (not m.is_staff or exists(select 1 from public.portal_staff st where st.user_id=m.user_id and st.active))
 and (b.owner_user_id=p_actor or (b.address='info@nexint.eu' and exists(select 1 from portal_private.inbox_shared_delegates d where d.mailbox=b.address and d.user_id=p_actor and d.active))));
$$;
revoke all on function portal_private.inbox_actor_operates_mailbox(text,uuid) from public,anon,authenticated,service_role;
create or replace function portal_private.inbox_mailbox_owner(p_mailbox text) returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.is_active() and portal_private.is_admin() and portal_private.session_mfa_allowed() and portal_private.inbox_actor_operates_mailbox(p_mailbox,auth.uid());
$$;
create or replace function portal_private.inbox_owner() returns boolean language sql stable security definer set search_path='' as $$select portal_private.inbox_mailbox_owner('info@nexint.eu')$$;
CREATE OR REPLACE FUNCTION public.inbox_claim_send(p_id uuid, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$declare j public.portal_inbox_outbox;m public.portal_inbox_messages;begin
 select * into j from public.portal_inbox_outbox where id=p_id;
 if not found then raise exception 'Approved reply unavailable';end if;
 select * into m from public.portal_inbox_messages where id=j.message_id for update;
 select * into j from public.portal_inbox_outbox where id=p_id for update;
 if not found or j.state<>'queued' or j.approved_by<>p_actor or not (portal_private.inbox_actor_operates_mailbox(m.mailbox,p_actor) and portal_private.inbox_mailbox_send(m.mailbox) and true) then raise exception 'Approved reply unavailable';end if;
 select * into m from public.portal_inbox_messages where id=j.message_id for update;
 if m.status<>'sending' or j.digest<>encode(sha256(convert_to(j.payload::text,'UTF8')),'hex') then raise exception 'Approval integrity check failed';end if;
 update public.portal_inbox_outbox set state='sending',lease=gen_random_uuid() where id=p_id returning * into j;
 return to_jsonb(j);
end;$function$;

CREATE OR REPLACE FUNCTION public.inbox_claim_rewrite(p_id uuid, p_actor uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r public.portal_inbox_rewrites;m public.portal_inbox_messages;
begin
 select * into r from public.portal_inbox_rewrites where id=p_id;
 if not found then raise exception 'Rewrite unavailable';end if;
 select * into m from public.portal_inbox_messages where id=r.message_id for update;
 select * into r from public.portal_inbox_rewrites where id=p_id for update;
 if r.state<>'queued' or r.actor<>p_actor or m.revision<>r.source_revision or m.status in('sending','sent','closed','delivery_uncertain') or not (portal_private.inbox_actor_operates_mailbox(m.mailbox,p_actor) and true) then raise exception 'Rewrite changed or already processing';end if;
 update public.portal_inbox_rewrites set state='processing',lease=gen_random_uuid() where id=p_id returning * into r;
 return to_jsonb(r)||jsonb_build_object('source',jsonb_build_object('mailbox',m.mailbox,'subject',m.subject,'body',left(m.body,16000)));
end;$function$;

commit;
