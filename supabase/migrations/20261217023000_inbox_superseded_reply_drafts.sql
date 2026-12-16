begin;
-- Retain the latest working reply for this confirmed duplicate IAI source.
-- Preserve every older text and approval event as closed history; never mark it sent.
do $cleanup$
declare keep_id uuid;r record;
begin
 select id into keep_id from public.portal_inbox_messages
 where mailbox='info@nexint.eu' and parent_id='6523fd37-5118-468d-a5ab-b6c08bc20d50'::uuid
 and lower(draft_to)='contact@iaiinvestmentsgroup.com' and 'outgoing_draft'=any(flags)
 and status in('new','draft','awaiting_approval') order by updated_at desc,received_at desc,id desc limit 1;
 if keep_id is null then return;end if;
 for r in select m.id,m.status,m.revision from public.portal_inbox_messages m
 where m.mailbox='info@nexint.eu' and m.parent_id='6523fd37-5118-468d-a5ab-b6c08bc20d50'::uuid
 and lower(m.draft_to)='contact@iaiinvestmentsgroup.com' and 'outgoing_draft'=any(m.flags)
 and m.status in('new','draft','awaiting_approval') and m.id<>keep_id
 and not exists(select 1 from public.portal_inbox_outbox o where o.message_id=m.id and o.state in('queued','sending','delivery_uncertain'))
 for update of m loop
 update public.portal_inbox_messages set status='closed',revision=revision+1,updated_at=now() where id=r.id;
 insert into portal_private.inbox_events(message_id,actor,event,details)
 values(r.id,null,'duplicate_reply_draft_superseded',jsonb_build_object('previous_status',r.status,'previous_revision',r.revision,'retained_draft',keep_id,'body_preserved',true,'sent',false));
 end loop;
end;$cleanup$;
commit;
