begin;
alter table public.portal_inbox_sent_uids add column text_attempts integer not null default 1;
-- Retry missing text at most twice. Existing nonempty sent snapshots remain immutable.
create or replace function public.inbox_sent_known(p_mailbox text,p_folder text,p_validity text) returns jsonb language sql stable security definer set search_path='' as $$select coalesce(jsonb_agg(u.imap_uid),'[]'::jsonb) from public.portal_inbox_sent_uids u left join public.portal_inbox_sent_messages s on s.id=u.snapshot_id where u.mailbox=p_mailbox and u.folder=p_folder and u.uid_validity=p_validity and (s.id is null or s.body_state='available' or u.text_attempts>=3)$$;
do $patch$ declare definition text;old text;replacement text;begin
 definition:=pg_get_functiondef('public.inbox_store_sent(text,text,text,bigint,jsonb)'::regprocedure);
 old:=$old$if exists(select 1 from public.portal_inbox_sent_uids where mailbox=p_mailbox and folder=p_folder and uid_validity=p_validity and imap_uid=p_uid) then return null;end if;$old$;
 replacement:=$new$if exists(select 1 from public.portal_inbox_sent_uids where mailbox=p_mailbox and folder=p_folder and uid_validity=p_validity and imap_uid=p_uid) then
 select snapshot_id into sid from public.portal_inbox_sent_uids where mailbox=p_mailbox and folder=p_folder and uid_validity=p_validity and imap_uid=p_uid;
 if sid is not null and p_message->>'body_state'='available' and lower(p_message->>'from')=lower(p_mailbox) then
 update public.portal_inbox_sent_messages s set body=left(coalesce(p_message->>'body',''),300000),body_state='available' where s.id=sid and s.mailbox=p_mailbox and s.message_id=mid and s.body_state='unavailable' and s.body='' returning s.portal_message_id into pid;
 if found then
 update public.portal_inbox_messages set draft_body=left(coalesce(p_message->>'body',''),300000),flags=array_remove(flags,'sent_body_unavailable') where id=pid and 'external_sent'=any(flags) and status='sent' and coalesce(draft_body,'')='';
 insert into portal_private.inbox_events(message_id,actor,event,details) values(pid,null,'sent_text_recovered',jsonb_build_object('snapshot',sid,'previous_state','unavailable','sent',false));
 end if;end if;
 update public.portal_inbox_sent_uids set text_attempts=text_attempts+1 where mailbox=p_mailbox and folder=p_folder and uid_validity=p_validity and imap_uid=p_uid;
 return null;end if;$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Sent text repair patch mismatch';end if;execute replace(definition,old,replacement);
end $patch$;
-- A known oversized source is explicitly visible for manual review and must not block automatic body repair.
do $patch$ declare definition text;old text:=$old$and trim(body)=''$old$;replacement text:=$new$and trim(body)='' and not('source_requires_manual_review'=any(flags))$new$;begin
 definition:=pg_get_functiondef('public.inbox_body_repair_candidates(text,text)'::regprocedure);
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Body repair exclusion patch mismatch';end if;execute replace(definition,old,replacement);
end $patch$;

notify pgrst,'reload schema';
commit;
