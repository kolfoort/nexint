-- Resolve immutable original sources without exposing other mailboxes or drafts.
begin;
create or replace function public.inbox_original_source(p_id uuid,p_sent_id uuid default null)
returns jsonb language plpgsql stable security definer set search_path='' as $$
declare m public.portal_inbox_messages;s public.portal_inbox_sent_messages;j public.portal_inbox_outbox;u public.portal_inbox_sent_uids;
begin
 select * into m from public.portal_inbox_messages where id=p_id;
 if m.id is null or not portal_private.inbox_mailbox_owner(m.mailbox) then raise exception 'Mailbox owner with MFA required';end if;
 if p_sent_id is null then
  if 'outgoing_draft'=any(m.flags) or m.in_server_inbox=false then return null;end if;
  return jsonb_build_object('mailbox',m.mailbox,'folder','INBOX','imap_uid',m.imap_uid,'uid_validity',m.uid_validity,'sender',m.sender,'subject',m.subject,'message_id',m.message_id,'sent',false);
 end if;
 select * into s from public.portal_inbox_sent_messages where id=p_sent_id and portal_message_id=m.id and mailbox=m.mailbox;
 if s.id is not null then
  select * into u from public.portal_inbox_sent_uids where snapshot_id=s.id and mailbox=m.mailbox order by created_at desc limit 1;
  return jsonb_build_object('mailbox',m.mailbox,'folder',u.folder,'imap_uid',u.imap_uid,'uid_validity',u.uid_validity,'sender',s.from_address,'subject',s.subject,'message_id',s.message_id,'sent',true);
 end if;
 select * into j from public.portal_inbox_outbox where id=p_sent_id and message_id=m.id and state='sent';
 if j.id is null then return null;end if;
 return jsonb_build_object('mailbox',m.mailbox,'sender',j.payload->>'from','subject',j.payload->>'subject','message_id',j.smtp_message_id,'sent',true);
end$$;
revoke all on function public.inbox_original_source(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.inbox_original_source(uuid,uuid) to authenticated;
notify pgrst,'reload schema';
commit;
