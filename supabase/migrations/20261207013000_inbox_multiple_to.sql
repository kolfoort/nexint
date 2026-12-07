-- Keep the existing RPC shape and approved payloads backward compatible.
create function portal_private.inbox_to_addresses(p_to text) returns text[] language plpgsql immutable set search_path='' as $$declare addresses text[];begin
 if p_to is null or length(p_to)>13000 or p_to ~ '[\r\n]' then raise exception 'Valid recipients required';end if;
 addresses:=portal_private.inbox_addresses(array(select trim(x) from unnest(regexp_split_to_array(p_to,'[,;]')) x));
 if cardinality(addresses)=0 then raise exception 'At least one recipient required';end if;
 return addresses;
end;$$;
revoke all on function portal_private.inbox_to_addresses(text) from public,anon,authenticated,service_role;
create or replace function public.inbox_save_draft(p_id uuid,p_revision integer,p_to text,p_subject text,p_body text,p_language text,p_assigned uuid default null) returns integer language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;
begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if m.revision<>p_revision or m.status in('sending','sent','delivery_uncertain','closed') then raise exception 'Record changed or delivery locked; refresh';end if;
 if m.mailbox=any(portal_private.inbox_to_addresses(p_to)) then raise exception 'Valid external recipient required';end if;
 if length(trim(p_subject)) not between 1 and 200 or p_subject ~ '[\r\n]' or length(trim(p_body)) not between 1 and 12000 or p_language not in('nl','en','de','es','ar') then raise exception 'Complete reply required';end if;
 if m.mailbox<>'info@nexint.eu' and p_assigned is not null then raise exception 'Personal mailbox cannot be assigned';end if;
 if m.mailbox='info@nexint.eu' and p_assigned is distinct from m.assigned_to and not portal_private.inbox_mailbox_owner(m.mailbox) then raise exception 'Only JP can assign intake';end if;
 if p_assigned is not null and not exists(select 1 from public.portal_members a left join public.portal_staff s on s.user_id=a.user_id where a.user_id=p_assigned and a.active and (a.is_admin or (a.is_staff and s.active and s.role='sales_operations'))) then raise exception 'Active employee required';end if;
 update public.portal_inbox_messages set draft_to=array_to_string(portal_private.inbox_to_addresses(p_to),', '),draft_subject=trim(p_subject),draft_body=trim(p_body),draft_language=p_language,assigned_to=p_assigned,status='awaiting_approval',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event) values(p_id,auth.uid(),'draft_saved_approval_required');
 return m.revision+1;
end;$$;

create or replace function public.inbox_save_reply(p_id uuid,p_revision integer,p_to text,p_cc text[],p_bcc text[],p_subject text,p_body text,p_language text,p_assigned uuid default null) returns integer language plpgsql security definer set search_path='' as $$declare mailbox_address text;cc text[];bcc text[];rev integer;begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 select mailbox into mailbox_address from public.portal_inbox_messages where id=p_id;
 cc:=array(select x from unnest(portal_private.inbox_addresses(p_cc)) x where not x=any(portal_private.inbox_to_addresses(p_to)) and x<>mailbox_address);
 bcc:=array(select x from unnest(portal_private.inbox_addresses(p_bcc)) x where not x=any(portal_private.inbox_to_addresses(p_to)) and x<>mailbox_address and not x=any(cc));
 if cardinality(cc)+cardinality(bcc)+cardinality(portal_private.inbox_to_addresses(p_to))>50 then raise exception 'Maximum 50 recipients';end if;
 rev:=public.inbox_save_draft(p_id,p_revision,p_to,p_subject,p_body,p_language,p_assigned);
 update public.portal_inbox_messages set draft_cc=cc,draft_bcc=bcc,cc_initialized=true where id=p_id;
 return rev;
end;$$;

create or replace function public.inbox_request_rewrite(p_request uuid,p_message uuid,p_revision integer,p_instruction text,p_working jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;r public.portal_inbox_rewrites;working jsonb;assigned uuid;
begin
 if not portal_private.inbox_owns_message(p_message) then raise exception 'JP approval account with MFA required';end if;
 if p_request is null or p_message is null then raise exception 'Rewrite identifiers required';end if;
 select * into m from public.portal_inbox_messages where id=p_message for update;
 if not found or m.revision<>p_revision or m.status in('sending','sent','closed','delivery_uncertain') then raise exception 'Reply changed or delivery locked; refresh';end if;
 if length(trim(p_instruction)) not between 1 and 2000 or p_instruction is null or jsonb_typeof(p_working) is distinct from 'object' or octet_length(p_working::text)>18000 then raise exception 'A short operator instruction and current draft are required';end if;
 if m.mailbox=any(portal_private.inbox_to_addresses(p_working->>'to')) then raise exception 'Valid external recipient required';end if;
 if coalesce(length(trim(p_working->>'subject')),0) not between 1 and 200 or (p_working->>'subject') ~ '[\r\n]' or coalesce(length(p_working->>'body'),0)>12000 or coalesce(p_working->>'language','') not in('nl','en','de','es','ar') then raise exception 'Complete current draft required';end if;
 assigned:=nullif(p_working->>'assigned','')::uuid;
 if m.mailbox<>'info@nexint.eu' and assigned is not null then raise exception 'Personal mailbox cannot be assigned';end if;
 if assigned is not null and not exists(select 1 from public.portal_members a left join public.portal_staff s on s.user_id=a.user_id where a.user_id=assigned and a.active and (a.is_admin or (a.is_staff and s.active and s.role='sales_operations'))) then raise exception 'Active trader or management required';end if;
 working:=jsonb_build_object('to',array_to_string(portal_private.inbox_to_addresses(p_working->>'to'),', '),'subject',p_working->>'subject','body',p_working->>'body','language',p_working->>'language','assigned',assigned,'cc',to_jsonb(portal_private.inbox_addresses(array(select jsonb_array_elements_text(coalesce(p_working->'cc','[]'::jsonb))))),'bcc',to_jsonb(portal_private.inbox_addresses(array(select jsonb_array_elements_text(coalesce(p_working->'bcc','[]'::jsonb))))));
 select * into r from public.portal_inbox_rewrites where id=p_request;
 if found then
  if r.actor<>auth.uid() or r.message_id<>p_message or r.source_revision<>p_revision or r.instruction<>trim(p_instruction) or r.working_draft<>working then raise exception 'Request identifier already used';end if;
  return jsonb_build_object('id',r.id,'state',r.state,'result',r.result);
 end if;
 insert into public.portal_inbox_rewrites(id,message_id,actor,source_revision,instruction,working_draft,saved_draft) values(p_request,p_message,auth.uid(),m.revision,trim(p_instruction),working,jsonb_build_object('to',m.draft_to,'subject',m.draft_subject,'body',m.draft_body,'language',m.draft_language,'assigned',m.assigned_to,'ai_assisted',m.ai_assisted,'cc',m.draft_cc,'bcc',m.draft_bcc));
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_message,auth.uid(),'ai_rewrite_started',jsonb_build_object('rewrite',p_request,'source_revision',m.revision));
 return jsonb_build_object('id',p_request,'state','queued');
end;$$;

create or replace function public.inbox_compose(p_mailbox text,p_to text,p_subject text,p_language text,p_source uuid default null,p_forward boolean default false) returns uuid language plpgsql security definer set search_path='' as $$declare mid uuid:=gen_random_uuid();m public.portal_inbox_messages;txt text:='';ref text;begin
 if not portal_private.inbox_mailbox_owner(p_mailbox) then raise exception 'Mailbox owner with MFA required';end if;
 if p_mailbox=any(portal_private.inbox_to_addresses(p_to)) or length(trim(p_subject)) not between 1 and 200 or p_subject ~ '[\r\n]' or p_language not in('nl','en','de','es','ar') then raise exception 'Valid recipient, subject and language required';end if;
 if p_source is not null then
 if not portal_private.inbox_owns_message(p_source) then raise exception 'Source not accessible';end if;select * into m from public.portal_inbox_messages where id=p_source;
 if m.mailbox<>p_mailbox then raise exception 'Mailbox mismatch';end if;
 if p_forward then txt:=E'\n\n---------- Forwarded message ----------\nFrom: '||m.sender||E'\nSubject: '||m.subject||E'\n\n'||left(m.body,10000);else select smtp_message_id into ref from public.portal_inbox_outbox where message_id=p_source and state='sent' order by sent_at desc limit 1;ref:=coalesce(ref,m.message_id);end if;
 end if;
 insert into public.portal_inbox_messages(id,mailbox,uid_validity,imap_uid,sender,subject,body,flags,status,draft_to,draft_subject,draft_body,draft_language,parent_id,message_id,reference_ids,cc_initialized)
 values(mid,p_mailbox,'portal:'||mid,1,case when p_source is not null then m.sender else p_mailbox end,trim(p_subject),case when p_source is not null then m.body else '' end,array['outgoing_draft'],'draft',array_to_string(portal_private.inbox_to_addresses(p_to),', '),trim(p_subject),txt,p_language,case when not p_forward then p_source else null end,ref,case when ref is null then '{}'::text[] else array[ref] end,true);
 insert into portal_private.inbox_events(message_id,actor,event) values(mid,auth.uid(),case when p_forward then 'forward_draft_created' else 'outgoing_draft_created' end);
 return mid;end$$;
