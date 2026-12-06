-- User-authorized removal of internal daily AI quotas. Provider credit/rate limits still apply.
-- Ownership, MFA, leases, duplicate protection, validation and explicit sending approval are unchanged.
create or replace function public.inbox_request_rewrite(p_request uuid,p_message uuid,p_revision integer,p_instruction text,p_working jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;r public.portal_inbox_rewrites;working jsonb;assigned uuid;
begin
 if not portal_private.inbox_owns_message(p_message) then raise exception 'JP approval account with MFA required';end if;
 if p_request is null or p_message is null then raise exception 'Rewrite identifiers required';end if;
 select * into m from public.portal_inbox_messages where id=p_message for update;
 if not found or m.revision<>p_revision or m.status in('sending','sent','closed','delivery_uncertain') then raise exception 'Reply changed or delivery locked; refresh';end if;
 if length(trim(p_instruction)) not between 1 and 2000 or p_instruction is null or jsonb_typeof(p_working) is distinct from 'object' or octet_length(p_working::text)>18000 then raise exception 'A short operator instruction and current draft are required';end if;
 if coalesce(p_working->>'to','') !~ '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}$' or length(p_working->>'to')>254 or (p_working->>'to') ~ '[\r\n]' or lower(p_working->>'to')=m.mailbox then raise exception 'Valid external recipient required';end if;
 if coalesce(length(trim(p_working->>'subject')),0) not between 1 and 200 or (p_working->>'subject') ~ '[\r\n]' or coalesce(length(p_working->>'body'),0)>12000 or coalesce(p_working->>'language','') not in('nl','en','de','es','ar') then raise exception 'Complete current draft required';end if;
 assigned:=nullif(p_working->>'assigned','')::uuid;
 if m.mailbox<>'info@nexint.eu' and assigned is not null then raise exception 'Personal mailbox cannot be assigned';end if;
 if assigned is not null and not exists(select 1 from public.portal_members a left join public.portal_staff s on s.user_id=a.user_id where a.user_id=assigned and a.active and (a.is_admin or (a.is_staff and s.active and s.role='sales_operations'))) then raise exception 'Active trader or management required';end if;
 working:=jsonb_build_object('to',lower(p_working->>'to'),'subject',p_working->>'subject','body',p_working->>'body','language',p_working->>'language','assigned',assigned,'cc',to_jsonb(portal_private.inbox_addresses(array(select jsonb_array_elements_text(coalesce(p_working->'cc','[]'::jsonb))))),'bcc',to_jsonb(portal_private.inbox_addresses(array(select jsonb_array_elements_text(coalesce(p_working->'bcc','[]'::jsonb))))));
 select * into r from public.portal_inbox_rewrites where id=p_request;
 if found then
  if r.actor<>auth.uid() or r.message_id<>p_message or r.source_revision<>p_revision or r.instruction<>trim(p_instruction) or r.working_draft<>working then raise exception 'Request identifier already used';end if;
  return jsonb_build_object('id',r.id,'state',r.state,'result',r.result);
 end if;
 insert into public.portal_inbox_rewrites(id,message_id,actor,source_revision,instruction,working_draft,saved_draft) values(p_request,p_message,auth.uid(),m.revision,trim(p_instruction),working,jsonb_build_object('to',m.draft_to,'subject',m.draft_subject,'body',m.draft_body,'language',m.draft_language,'assigned',m.assigned_to,'ai_assisted',m.ai_assisted,'cc',m.draft_cc,'bcc',m.draft_bcc));
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_message,auth.uid(),'ai_rewrite_started',jsonb_build_object('rewrite',p_request,'source_revision',m.revision));
 return jsonb_build_object('id',p_request,'state','queued');
end;$$;
create or replace function public.inbox_claim_ai(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;token uuid:=gen_random_uuid();begin
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.status<>'new' or lower(m.sender)=lower(m.mailbox) or cardinality(m.flags)>0 or (m.ai_lease is not null and m.ai_started_at>now()-interval '5 minutes') then raise exception 'Message requires manual review or already drafted';end if;
 update public.portal_inbox_messages set ai_lease=token,ai_started_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,event) values(p_id,'ai_draft_started');
 return to_jsonb(m)||jsonb_build_object('ai_lease',token);
end;$$;
create or replace function public.inbox_prepare_translation(p_message uuid,p_kind text,p_language text,p_working jsonb default null,p_retry boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;r public.portal_inbox_translations;content jsonb;hash text;source_language text;
begin
 if not portal_private.inbox_allowed(p_message) then raise exception 'Inbox record not accessible';end if;
 if p_kind not in('source','reply') or p_language not in('nl','en','de','es','ar') then raise exception 'Unsupported translation';end if;
 select * into m from public.portal_inbox_messages where id=p_message;
 if not found then raise exception 'Message unavailable';end if;
 if p_kind='source' then content:=jsonb_build_object('subject',m.subject,'body',m.body,'summary',coalesce(m.summary,''));source_language:=m.source_language;
 else
  if jsonb_typeof(p_working) is distinct from 'object' or coalesce(length(p_working->>'body'),0) not between 1 and 12000 or coalesce(length(p_working->>'subject'),0) not between 1 and 200 or coalesce(p_working->>'language','') not in('nl','en','de','es','ar') then raise exception 'Complete reply required';end if;
  content:=jsonb_build_object('subject',p_working->>'subject','body',p_working->>'body','summary','');source_language:=p_working->>'language';
 end if;
 if source_language=p_language then return jsonb_build_object('state','ready','same_language',true,'result',content||jsonb_build_object('source_language',source_language));end if;
 hash:=encode(sha256(convert_to(content::text||':translation-v1','UTF8')),'hex');
 insert into public.portal_inbox_translations(message_id,kind,target_language,source_hash,input) values(p_message,p_kind,p_language,hash,content) on conflict(message_id,kind,target_language,source_hash) do nothing;
 select * into r from public.portal_inbox_translations where message_id=p_message and kind=p_kind and target_language=p_language and source_hash=hash for update;
 if r.state='ready' then return jsonb_build_object('state','ready','cached',true,'result',r.result);end if;
 if r.state='processing' and r.started_at>now()-interval '90 seconds' then return jsonb_build_object('state','processing');end if;
 if r.state='failed' and p_retry is distinct from true then return jsonb_build_object('state','failed');end if;
 update public.portal_inbox_translations set state='processing',lease=gen_random_uuid(),started_at=now(),result=null where id=r.id returning * into r;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_message,auth.uid(),'private_translation_started',jsonb_build_object('kind',p_kind,'language',p_language,'translation',r.id));
 return jsonb_build_object('id',r.id,'lease',r.lease,'state','claimed','input',r.input,'target_language',r.target_language);
end;$$;
