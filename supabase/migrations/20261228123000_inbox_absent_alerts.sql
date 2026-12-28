begin;
create or replace function public.inbox_reconcile_seen(p_mailbox text,p_validity text,p_uids bigint[],p_seen bigint[],p_snapshot_at timestamptz) returns integer language plpgsql security definer set search_path='' as $$
declare affected integer;begin
 if not exists(select 1 from public.portal_inbox_mailboxes where address=p_mailbox and sync_enabled and uid_validity=p_validity) then raise exception 'Current mailbox snapshot required';end if;
 if p_uids is null or p_seen is null or cardinality(p_uids)>200000 or cardinality(p_seen)>200000
 or exists(select 1 from unnest(p_uids||p_seen) n where n is null or n<1)
 or not(p_seen <@ p_uids) or p_snapshot_at is null or p_snapshot_at>now()+interval '1 minute' or p_snapshot_at<now()-interval '10 minutes' then raise exception 'Invalid flags snapshot';end if;
 update public.portal_inbox_messages m set server_seen_at=case when m.imap_uid=any(p_seen) then coalesce(m.server_seen_at,p_snapshot_at) else null end,server_flags_checked_at=p_snapshot_at
 where m.mailbox=p_mailbox and m.uid_validity=p_validity and m.imap_uid=any(p_uids) and m.in_server_inbox
 and not('outgoing_draft'=any(m.flags)) and not('external_sent'=any(m.flags))
 and (m.server_flags_checked_at is null or m.server_flags_checked_at<=p_snapshot_at);
 get diagnostics affected=row_count;
 update portal_private.hub_notifications n set read_at=coalesce(n.read_at,m.server_seen_at)
 from public.portal_inbox_messages m where n.kind='mail' and n.source_id=m.id and n.mailbox=p_mailbox and m.mailbox=p_mailbox
 and m.uid_validity=p_validity and m.imap_uid=any(p_seen) and m.server_seen_at is not null and n.read_at is null;
 -- Dismiss mail alerts whose absence was confirmed by this mailbox's recent presence snapshot.
 update portal_private.hub_notifications n set read_at=p_snapshot_at
 from public.portal_inbox_messages m where n.kind='mail' and n.read_at is null and n.source_id=m.id
 and n.mailbox=p_mailbox and m.mailbox=p_mailbox and not m.in_server_inbox
 and m.presence_checked_at between p_snapshot_at-interval '10 minutes' and p_snapshot_at
 and (m.uid_validity<>p_validity or not(m.imap_uid=any(p_uids)))
 and not('outgoing_draft'=any(m.flags)) and not('external_sent'=any(m.flags));
 return affected;
end;$$;
NOTIFY pgrst,'reload schema';
commit;
