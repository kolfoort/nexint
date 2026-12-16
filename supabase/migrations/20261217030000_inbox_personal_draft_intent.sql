begin;
-- Existing AI proposals and historical operator tests are not personal saved drafts.
alter table public.portal_inbox_messages add column if not exists personal_draft_saved_at timestamptz;
create or replace function public.inbox_save_personal_reply(p_id uuid,p_revision integer,p_to text,p_cc text[],p_bcc text[],p_subject text,p_body text,p_language text,p_assigned uuid default null) returns integer language plpgsql security definer set search_path='' as $$
declare rev integer;
begin
 -- Delegate all current mailbox ownership, MFA, recipient and revision checks.
 rev:=public.inbox_save_reply(p_id,p_revision,p_to,p_cc,p_bcc,p_subject,p_body,p_language,p_assigned);
 update public.portal_inbox_messages set personal_draft_saved_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_id,auth.uid(),'personal_draft_saved',jsonb_build_object('revision',rev,'sent',false));
 return rev;
end;$$;
revoke all on function public.inbox_save_personal_reply(uuid,integer,text,text[],text[],text,text,text,uuid) from public,anon,authenticated,service_role;
grant execute on function public.inbox_save_personal_reply(uuid,integer,text,text[],text[],text,text,text,uuid) to authenticated;
do $filter$ declare f text;old text;replacement text;begin
 f:=pg_get_functiondef('public.inbox_search(text,text,text,integer,timestamptz,timestamptz,boolean)'::regprocedure);
 old:=$old$when 'drafts' then m.status in('draft','awaiting_approval') and ('outgoing_draft'=any(m.flags) or exists(select 1 from portal_private.inbox_events saved where saved.message_id=m.id and saved.event='draft_saved_approval_required' and saved.actor is not null and not exists(select 1 from portal_private.inbox_events applied join public.portal_inbox_rewrites r on r.id::text=applied.details->>'rewrite' where applied.message_id=m.id and applied.event='rewrite_applied_approval_required' and applied.created_at=saved.created_at and r.instruction like '[AUTO_INITIAL_DRAFT]%')))$old$;
 replacement:=$new$when 'drafts' then m.status in('draft','awaiting_approval') and m.personal_draft_saved_at is not null$new$;
 if position(replacement in f)>0 then return;end if;
 if (length(f)-length(replace(f,old,'')))/length(old)<>1 then raise exception 'Personal draft filter mismatch';end if;
 execute replace(f,old,replacement);
end;$filter$;
notify pgrst,'reload schema';
commit;
