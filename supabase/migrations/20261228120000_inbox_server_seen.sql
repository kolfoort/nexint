begin;
alter table public.portal_inbox_messages add column server_seen_at timestamptz;
alter table public.portal_inbox_messages add column server_flags_checked_at timestamptz;
create function public.inbox_reconcile_seen(p_mailbox text,p_validity text,p_uids bigint[],p_seen bigint[],p_snapshot_at timestamptz) returns integer language plpgsql security definer set search_path='' as $$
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
 return affected;
end;$$;
revoke all on function public.inbox_reconcile_seen(text,text,bigint[],bigint[],timestamptz) from public,anon,authenticated,service_role;
grant execute on function public.inbox_reconcile_seen(text,text,bigint[],bigint[],timestamptz) to service_role;
create or replace function public.inbox_read_states(p_ids uuid[]) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.is_active() or not portal_private.session_mfa_allowed() then raise exception 'Active verified account required';end if;
 if coalesce(cardinality(p_ids),0)>100 then raise exception 'Too many messages';end if;
 return coalesce((select jsonb_object_agg(m.id,coalesce(r.read_at,m.server_seen_at)) from public.portal_inbox_messages m left join portal_private.inbox_read_receipts r on r.message_id=m.id and r.user_id=auth.uid() where m.id=any(p_ids) and portal_private.inbox_allowed(m.id)),'{}'::jsonb);
end;$$;
create function public.inbox_set_seen_state(p_id uuid,p_actor uuid,p_read boolean,p_validity text,p_uid bigint) returns void language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;begin
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if m.id is null or p_read is null or not portal_private.inbox_actor_operates_mailbox(m.mailbox,p_actor) or not m.in_server_inbox or m.uid_validity<>p_validity or m.imap_uid<>p_uid or 'outgoing_draft'=any(m.flags) or 'external_sent'=any(m.flags) then raise exception 'Current received message and mailbox owner required';end if;
 update public.portal_inbox_messages set server_seen_at=case when p_read then now() else null end,server_flags_checked_at=now() where id=p_id;
 if p_read then
  insert into portal_private.inbox_read_receipts(user_id,message_id) values(p_actor,p_id) on conflict do nothing;
 else
  delete from portal_private.inbox_read_receipts where user_id=p_actor and message_id=p_id;
 end if;
 update portal_private.hub_notifications set read_at=case when p_read then coalesce(read_at,now()) else null end where user_id=p_actor and kind='mail' and source_id=p_id;
end;$$;
revoke all on function public.inbox_set_seen_state(uuid,uuid,boolean,text,bigint) from public,anon,authenticated,service_role;
grant execute on function public.inbox_set_seen_state(uuid,uuid,boolean,text,bigint) to service_role;
NOTIFY pgrst,'reload schema';
commit;
