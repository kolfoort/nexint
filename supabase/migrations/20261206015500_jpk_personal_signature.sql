-- JPK replies use the personal Nexora signature, with the same private-image ownership checks.
-- Activate only after the Edge handler supports template 6.
create or replace function public.inbox_approve_send(p_id uuid,p_revision integer,p_confirm boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$declare signature text;m public.portal_inbox_messages;j public.portal_inbox_outbox;content jsonb;job uuid:=gen_random_uuid();begin
 if not portal_private.inbox_owns_message(p_id) or p_confirm is distinct from true then raise exception 'Only this mailbox owner can explicitly approve this exact reply';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.revision<>p_revision or m.status<>'awaiting_approval' or nullif(trim(m.draft_body),'') is null then raise exception 'Save and review this exact draft before approval';end if;
 if not portal_private.inbox_mailbox_send(m.mailbox) then raise exception 'Draft-only mode: sending disabled';end if;
 if m.mailbox in('jp@kolfoort.com','jpk@nexint.eu') then select png_base64 into signature from public.commission_assets where name='signature';if signature is null then raise exception 'Saved JP signature required';end if;end if;
 content:=jsonb_build_object('from',m.mailbox,'to',m.draft_to,'subject',m.draft_subject,'body',m.draft_body,'language',m.draft_language,'ai_assisted',m.ai_assisted,'cc',m.draft_cc,'bcc',m.draft_bcc,'in_reply_to',case when m.message_id ~ '^<[^<>[:space:]]{1,240}>$' then m.message_id else null end,'template_version',6,'brand',case when m.mailbox='jp@kolfoort.com' then 'kolfoort' else 'nexora' end);
 content:=content||jsonb_build_object('signature_png',signature);
 insert into public.portal_inbox_outbox(id,message_id,approved_revision,approved_by,payload,digest,smtp_message_id) values(job,p_id,m.revision,auth.uid(),content,encode(sha256(convert_to(content::text,'UTF8')),'hex'),'<inbox-'||job||'@'||split_part(m.mailbox,'@',2)||'>') returning * into j;
 update public.portal_inbox_messages set status='sending',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_id,auth.uid(),'exact_reply_approved',jsonb_build_object('revision',m.revision,'job',job,'digest',j.digest,'mailbox',m.mailbox));return jsonb_build_object('id',job);
end;$$;
-- Private preview asset; never publish the handwritten image as a public file.
create or replace function public.inbox_mailbox_signature(p_mailbox text) returns text language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.inbox_mailbox_owner(p_mailbox) then raise exception 'Mailbox owner with MFA required';end if;
 if p_mailbox not in('jp@kolfoort.com','jpk@nexint.eu') then return null;end if;
 return (select png_base64 from public.commission_assets where name='signature');
end;$$;
revoke all on function public.inbox_mailbox_signature(text) from public,anon,authenticated,service_role;
grant execute on function public.inbox_mailbox_signature(text) to authenticated;
