begin;
alter table public.portal_inbox_messages add column if not exists source_recovery_attempts integer not null default 0;
create or replace function public.inbox_source_recovery_candidates(p_mailbox text) returns jsonb language sql stable security definer set search_path='' as $$
 select case when portal_private.inbox_mailbox_sync(p_mailbox) then coalesce((select jsonb_agg(to_jsonb(x)) from(select id,mailbox,imap_uid,uid_validity,message_id,sender,subject from public.portal_inbox_messages where mailbox=p_mailbox and trim(body)='' and message_id is not null and 'source_requires_manual_review'=any(flags) and not('outgoing_draft'=any(flags)) and source_recovery_attempts<3 order by received_at desc limit 1)x),'[]'::jsonb) else '[]'::jsonb end;
$$;
create or replace function public.inbox_finish_source_recovery(p_id uuid,p_mailbox text,p_validity text,p_uid bigint,p_message_id text,p_body text,p_files boolean) returns boolean language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;begin
 if not portal_private.inbox_mailbox_sync(p_mailbox) then raise exception 'Enabled mailbox required';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.mailbox<>p_mailbox or m.uid_validity is distinct from p_validity or m.imap_uid is distinct from p_uid or m.message_id is distinct from p_message_id or trim(m.body)<>'' or not('source_requires_manual_review'=any(m.flags)) or 'outgoing_draft'=any(m.flags) or m.source_recovery_attempts>=3 then return false;end if;
 if p_body is not null and length(trim(p_body)) not between 1 and 300000 then raise exception 'Bounded source text required';end if;
 update public.portal_inbox_messages set source_recovery_attempts=source_recovery_attempts+1,
 body=coalesce(p_body,body),flags=case when p_body is null then flags when p_files then array_replace(flags,'source_requires_manual_review','source_files_in_original') else array_remove(flags,'source_requires_manual_review') end,
 revision=revision+case when p_body is not null and status in('new','draft','awaiting_approval') then 1 else 0 end,updated_at=case when p_body is not null then now() else updated_at end where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_id,null,case when p_body is null then 'source_recovery_attempt_failed' else 'source_text_recovered' end,jsonb_build_object('files_in_original',p_files,'sent',false));return p_body is not null;
end;$$;
revoke all on function public.inbox_source_recovery_candidates(text),public.inbox_finish_source_recovery(uuid,text,text,bigint,text,text,boolean) from public,anon,authenticated,service_role;
grant execute on function public.inbox_source_recovery_candidates(text),public.inbox_finish_source_recovery(uuid,text,text,bigint,text,text,boolean) to service_role;
commit;
