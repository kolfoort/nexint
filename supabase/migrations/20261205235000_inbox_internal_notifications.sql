-- Own platform notifications remain stored and visible under All messages, but are
-- not new trade enquiries. No messages, drafts, attachments or approvals are deleted.
update public.portal_inbox_messages set flags=array_append(flags,'internal_notification')
where lower(sender)=lower(mailbox) and not flags @> array['internal_notification']::text[];
create or replace function public.inbox_claim_ai(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;token uuid:=gen_random_uuid();begin
 if (select count(*) from portal_private.inbox_events where event='ai_draft_started' and created_at>now()-interval '1 day')>=30 then raise exception 'Daily AI intake limit reached';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.status<>'new' or lower(m.sender)=lower(m.mailbox) or cardinality(m.flags)>0 or (m.ai_lease is not null and m.ai_started_at>now()-interval '5 minutes') then raise exception 'Message requires manual review or already drafted';end if;
 update public.portal_inbox_messages set ai_lease=token,ai_started_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,event) values(p_id,'ai_draft_started');
 return to_jsonb(m)||jsonb_build_object('ai_lease',token);
end;$$;
create or replace function public.inbox_ai_candidates() returns jsonb language sql stable security definer set search_path='' as $$select coalesce(jsonb_agg(id),'[]'::jsonb) from (select id from public.portal_inbox_messages where status='new' and lower(sender)<>lower(mailbox) and cardinality(flags)=0 and (ai_lease is null or ai_started_at<now()-interval '5 minutes') order by received_at desc limit 3)m$$;
