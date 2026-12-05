-- Recipient lists are operator-reviewed, immutable with the approved version, and never chosen by AI.
alter table public.portal_inbox_messages add column received_to text[] not null default '{}',add column received_cc text[] not null default '{}',add column recipients_imported boolean not null default false,add column draft_cc text[] not null default '{}',add column draft_bcc text[] not null default '{}';
create function portal_private.inbox_addresses(p_list text[]) returns text[] language plpgsql immutable set search_path='' as $$declare v text;result text[]:='{}';begin
 if coalesce(cardinality(p_list),0)>50 then raise exception 'Maximum 50 recipients';end if;
 foreach v in array coalesce(p_list,'{}'::text[]) loop
  if v is null or length(v)>254 or v ~ '[\r\n]' or v !~ '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}$' then raise exception 'Invalid recipient address';end if;
  v:=lower(v);if not v=any(result) then result:=array_append(result,v);end if;
 end loop;return result;
end;$$;
revoke all on function portal_private.inbox_addresses(text[]) from public,anon,authenticated,service_role;
create function public.inbox_save_reply(p_id uuid,p_revision integer,p_to text,p_cc text[],p_bcc text[],p_subject text,p_body text,p_language text,p_assigned uuid default null) returns integer language plpgsql security definer set search_path='' as $$declare cc text[];bcc text[];rev integer;begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 cc:=array(select x from unnest(portal_private.inbox_addresses(p_cc)) x where x<>lower(p_to) and x<>'info@nexint.eu');
 bcc:=array(select x from unnest(portal_private.inbox_addresses(p_bcc)) x where x<>lower(p_to) and x<>'info@nexint.eu' and not x=any(cc));
 if cardinality(cc)+cardinality(bcc)+1>50 then raise exception 'Maximum 50 recipients';end if;
 rev:=public.inbox_save_draft(p_id,p_revision,p_to,p_subject,p_body,p_language,p_assigned);
 update public.portal_inbox_messages set draft_cc=cc,draft_bcc=bcc where id=p_id;
 return rev;
end;$$;
create function public.inbox_store_recipients(p_id uuid,p_to text[],p_cc text[]) returns void language plpgsql security definer set search_path='' as $$begin
 update public.portal_inbox_messages set received_to=portal_private.inbox_addresses(p_to),received_cc=portal_private.inbox_addresses(p_cc),recipients_imported=true where id=p_id and recipients_imported=false;
end;$$;
create function public.inbox_recipient_backfill(p_validity text) returns jsonb language sql stable security definer set search_path='' as $$select coalesce(jsonb_agg(jsonb_build_object('id',id,'uid',imap_uid)),'[]'::jsonb) from (select id,imap_uid from public.portal_inbox_messages where uid_validity=p_validity and recipients_imported=false order by received_at desc limit 25)r$$;
create or replace function public.inbox_request_rewrite(p_request uuid,p_message uuid,p_revision integer,p_instruction text,p_working jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;r public.portal_inbox_rewrites;working jsonb;assigned uuid;
begin
 if not portal_private.inbox_owner() then raise exception 'JP approval account with MFA required';end if;
 if p_request is null or p_message is null then raise exception 'Rewrite identifiers required';end if;
 select * into m from public.portal_inbox_messages where id=p_message for update;
 if not found or m.revision<>p_revision or m.status in('sending','sent','closed','delivery_uncertain') then raise exception 'Reply changed or delivery locked; refresh';end if;
 if length(trim(p_instruction)) not between 1 and 2000 or p_instruction is null or jsonb_typeof(p_working) is distinct from 'object' or octet_length(p_working::text)>18000 then raise exception 'A short operator instruction and current draft are required';end if;
 if coalesce(p_working->>'to','') !~ '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}$' or length(p_working->>'to')>254 or (p_working->>'to') ~ '[\r\n]' or lower(p_working->>'to')='info@nexint.eu' then raise exception 'Valid external recipient required';end if;
 if coalesce(length(trim(p_working->>'subject')),0) not between 1 and 200 or (p_working->>'subject') ~ '[\r\n]' or coalesce(length(p_working->>'body'),0)>12000 or coalesce(p_working->>'language','') not in('nl','en','de','es','ar') then raise exception 'Complete current draft required';end if;
 assigned:=nullif(p_working->>'assigned','')::uuid;
 if assigned is not null and not exists(select 1 from public.portal_members a left join public.portal_staff s on s.user_id=a.user_id where a.user_id=assigned and a.active and (a.is_admin or (a.is_staff and s.active and s.role='sales_operations'))) then raise exception 'Active trader or management required';end if;
 working:=jsonb_build_object('to',lower(p_working->>'to'),'subject',p_working->>'subject','body',p_working->>'body','language',p_working->>'language','assigned',assigned,'cc',to_jsonb(portal_private.inbox_addresses(array(select jsonb_array_elements_text(coalesce(p_working->'cc','[]'::jsonb))))),'bcc',to_jsonb(portal_private.inbox_addresses(array(select jsonb_array_elements_text(coalesce(p_working->'bcc','[]'::jsonb))))));
 select * into r from public.portal_inbox_rewrites where id=p_request;
 if found then
  if r.actor<>auth.uid() or r.message_id<>p_message or r.source_revision<>p_revision or r.instruction<>trim(p_instruction) or r.working_draft<>working then raise exception 'Request identifier already used';end if;
  return jsonb_build_object('id',r.id,'state',r.state,'result',r.result);
 end if;
 if (select count(*) from portal_private.inbox_events where event in('ai_draft_started','ai_rewrite_started') and created_at>now()-interval '1 day')>=30 then raise exception 'Daily AI limit reached';end if;
 insert into public.portal_inbox_rewrites(id,message_id,actor,source_revision,instruction,working_draft,saved_draft) values(p_request,p_message,auth.uid(),m.revision,trim(p_instruction),working,jsonb_build_object('to',m.draft_to,'subject',m.draft_subject,'body',m.draft_body,'language',m.draft_language,'assigned',m.assigned_to,'ai_assisted',m.ai_assisted,'cc',m.draft_cc,'bcc',m.draft_bcc));
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_message,auth.uid(),'ai_rewrite_started',jsonb_build_object('rewrite',p_request,'source_revision',m.revision));
 return jsonb_build_object('id',p_request,'state','queued');
end;$$;

create or replace function public.inbox_apply_rewrite(p_id uuid,p_revision integer) returns integer language plpgsql security definer set search_path='' as $$
declare r public.portal_inbox_rewrites;m public.portal_inbox_messages;new_revision integer;
begin
 if not portal_private.inbox_owner() then raise exception 'JP approval account with MFA required';end if;
 select * into r from public.portal_inbox_rewrites where id=p_id;
 if not found then raise exception 'Rewrite unavailable';end if;
 select * into m from public.portal_inbox_messages where id=r.message_id for update;
 select * into r from public.portal_inbox_rewrites where id=p_id for update;
 if r.actor<>auth.uid() or r.state<>'ready' or m.revision<>p_revision or m.revision<>r.source_revision or m.status in('sending','sent','closed','delivery_uncertain') then raise exception 'Reply changed; this proposal cannot overwrite it';end if;
 new_revision:=public.inbox_save_reply(m.id,m.revision,r.working_draft->>'to',array(select jsonb_array_elements_text(coalesce(r.working_draft->'cc','[]'::jsonb))),array(select jsonb_array_elements_text(coalesce(r.working_draft->'bcc','[]'::jsonb))),r.result->>'subject',r.result->>'body',r.result->>'language',nullif(r.working_draft->>'assigned','')::uuid);
 update public.portal_inbox_messages set ai_assisted=true where id=m.id;
 update public.portal_inbox_rewrites set state='applied' where id=r.id;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(m.id,auth.uid(),'rewrite_applied_approval_required',jsonb_build_object('rewrite',r.id,'revision',new_revision));
 return new_revision;
end;$$;
create or replace function public.inbox_approve_send(p_id uuid,p_revision integer,p_confirm boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;j public.portal_inbox_outbox;content jsonb;job uuid:=gen_random_uuid();
begin
 if not portal_private.inbox_owner() or p_confirm is distinct from true then raise exception 'Only JP can explicitly approve this exact reply';end if;
 if not exists(select 1 from public.portal_inbox_settings where send_enabled) then raise exception 'Draft-only mode: sending disabled';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.revision<>p_revision or m.status<>'awaiting_approval' or nullif(trim(m.draft_body),'') is null then raise exception 'Save and review this exact draft before approval';end if;
 content:=jsonb_build_object('from','info@nexint.eu','to',m.draft_to,'subject',m.draft_subject,'body',m.draft_body,'language',m.draft_language,'ai_assisted',m.ai_assisted,'in_reply_to',case when m.message_id ~ '^<[^<>[:space:]]{1,240}>$' then m.message_id else null end,'cc',m.draft_cc,'bcc',m.draft_bcc,'template_version',4);
 insert into public.portal_inbox_outbox(id,message_id,approved_revision,approved_by,payload,digest,smtp_message_id) values(job,p_id,m.revision,auth.uid(),content,encode(sha256(convert_to(content::text,'UTF8')),'hex'),'<inbox-'||job||'@nexint.eu>') returning * into j;
 update public.portal_inbox_messages set status='sending',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_id,auth.uid(),'exact_reply_approved',jsonb_build_object('revision',m.revision,'job',job,'digest',j.digest));
 return jsonb_build_object('id',job);
end;$$;

revoke all on function public.inbox_save_reply(uuid,integer,text,text[],text[],text,text,text,uuid),public.inbox_store_recipients(uuid,text[],text[]),public.inbox_recipient_backfill(text) from public,anon,authenticated,service_role;
grant execute on function public.inbox_save_reply(uuid,integer,text,text[],text[],text,text,text,uuid) to authenticated;
grant execute on function public.inbox_store_recipients(uuid,text[],text[]),public.inbox_recipient_backfill(text) to service_role;
