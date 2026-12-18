begin;
-- Save only user-entered outgoing compositions. Incomplete drafts cannot be approved.
create function public.inbox_save_composition(p_mailbox text,p_id uuid,p_revision integer,p_to text,p_cc text,p_bcc text,p_subject text,p_body text,p_language text,p_reply_persona text) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;cc text[];bcc text[];
begin
 if not portal_private.inbox_mailbox_owner(p_mailbox) then raise exception 'Mailbox owner required';end if;
 if p_id is null or p_revision is null or p_revision<0 or p_to is null or p_cc is null or p_bcc is null or p_subject is null or p_body is null or p_language is null then raise exception 'Composition fields required';end if;
 if p_reply_persona is null or p_reply_persona not in('nexa','emma') or (p_mailbox<>'info@nexint.eu' and p_reply_persona<>'nexa') then raise exception 'Invalid sender identity';end if;
 if length(p_to)>13000 or length(p_cc)>13000 or length(p_bcc)>13000 or length(p_subject)>200 or length(p_body)>12000 or (p_to||p_cc||p_bcc||p_subject) ~ E'[\\r\\n]' or p_language not in('nl','en','de','es','ar') then raise exception 'Composition outside limits';end if;
 cc:=array(select trim(x) from unnest(regexp_split_to_array(p_cc,'[,;]')) x where trim(x)<>'');
 bcc:=array(select trim(x) from unnest(regexp_split_to_array(p_bcc,'[,;]')) x where trim(x)<>'');
 if cardinality(cc)+cardinality(bcc)+cardinality(regexp_split_to_array(p_to,'[,;]'))>50 then raise exception 'Maximum 50 recipients';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found then
  if p_revision<>0 or nullif(trim(p_to||p_cc||p_bcc||p_subject||p_body),'') is null then raise exception 'Enter content before saving';end if;
  insert into public.portal_inbox_messages(id,mailbox,uid_validity,imap_uid,sender,subject,body,flags,status,draft_to,draft_cc,draft_bcc,draft_subject,draft_body,draft_language,cc_initialized,personal_draft_saved_at,reply_persona)
  values(p_id,p_mailbox,'portal:'||p_id,1,p_mailbox,p_subject,'',array['outgoing_draft','unsent_composition'],'draft',p_to,cc,bcc,p_subject,p_body,p_language,true,now(),p_reply_persona) returning * into m;
 else
  if m.mailbox<>p_mailbox or not ('unsent_composition'=any(m.flags)) or not ('outgoing_draft'=any(m.flags)) or m.parent_id is not null or m.revision<>p_revision or m.status not in('draft','awaiting_approval') then raise exception 'Composition changed or unavailable';end if;
  update public.portal_inbox_messages set subject=p_subject,draft_to=p_to,draft_cc=cc,draft_bcc=bcc,draft_subject=p_subject,draft_body=p_body,draft_language=p_language,reply_persona=p_reply_persona,status='draft',revision=revision+1,personal_draft_saved_at=now(),updated_at=now(),ai_lease=null where id=p_id returning * into m;
 end if;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(m.id,auth.uid(),'composition_saved',jsonb_build_object('revision',m.revision,'sent',false));
 return jsonb_build_object('id',m.id,'revision',m.revision);
end;$$;
revoke all on function public.inbox_save_composition(text,uuid,integer,text,text,text,text,text,text,text) from public,anon,authenticated,service_role;
grant execute on function public.inbox_save_composition(text,uuid,integer,text,text,text,text,text,text,text) to authenticated;
notify pgrst,'reload schema';
commit;
