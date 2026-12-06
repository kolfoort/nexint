-- Inbox workbench: private notes, follow-up, contacts, conversations, compose and frozen attachments.
alter table public.portal_inbox_messages add column if not exists parent_id uuid references public.portal_inbox_messages(id);
alter table public.portal_inbox_messages add column if not exists reference_ids text[] not null default '{}';
alter table public.portal_inbox_messages add column if not exists thread_headers_imported boolean not null default false;
create table public.portal_inbox_desk (
 message_id uuid primary key references public.portal_inbox_messages(id), revision integer not null default 1,
 stage text not null default 'action' check(stage in('action','waiting','done')), due_at timestamptz, note text not null default '' check(length(note)<=8000),
 contact_email text, company_id uuid references public.portal_companies(id), deal_id uuid,
 updated_by uuid, updated_at timestamptz not null default now()
);
create table public.portal_inbox_contacts (
 mailbox text not null references public.portal_inbox_mailboxes(address),email text not null,
 revision integer not null default 1, name text not null default '',greeting text not null default '',relationship text not null default '',
 language text not null default '' check(language in('','nl','en','de','es','ar')),style text not null default '' check(length(style)<=1200),
 updated_at timestamptz not null default now(),primary key(mailbox,email),check(length(name)<=150 and length(greeting)<=150 and length(relationship)<=150)
);
create table public.portal_inbox_outgoing_files (
 id uuid primary key default gen_random_uuid(),message_id uuid not null references public.portal_inbox_messages(id),
 name text not null check(length(name) between 1 and 200),mime_type text not null,bytes integer not null check(bytes between 1 and 15000000),
 object_path text not null unique,sha256 text not null check(sha256 ~ '^[0-9a-f]{64}$'),created_at timestamptz not null default now()
);
create table public.portal_inbox_analyses (
 id uuid primary key default gen_random_uuid(),message_id uuid not null references public.portal_inbox_messages(id),attachment_id uuid not null references public.portal_inbox_attachments(id),
 actor uuid not null,created_at timestamptz not null default now(),result jsonb not null
);
do $$declare t text;begin foreach t in array array['portal_inbox_desk','portal_inbox_contacts','portal_inbox_outgoing_files','portal_inbox_analyses'] loop
 execute format('alter table public.%I enable row level security',t);execute format('revoke all on public.%I from public,anon,authenticated,service_role',t);end loop;end$$;
create function public.inbox_desk_get(p_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$declare m public.portal_inbox_messages;begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 select * into m from public.portal_inbox_messages where id=p_id;
 return jsonb_build_object('desk',coalesce((select to_jsonb(d) from public.portal_inbox_desk d where message_id=p_id),jsonb_build_object('revision',0,'stage','action')),
 'contact',case when portal_private.inbox_owns_message(p_id) then (select to_jsonb(c) from public.portal_inbox_contacts c where mailbox=m.mailbox and email=coalesce(nullif(m.reply_to,''),m.sender)) else null end,
 'files',coalesce((select jsonb_agg(to_jsonb(f)-'object_path') from public.portal_inbox_outgoing_files f where message_id=p_id),'[]'::jsonb),
 'analyses',coalesce((select jsonb_agg(to_jsonb(a) order by created_at desc) from public.portal_inbox_analyses a where message_id=p_id),'[]'::jsonb));end$$;
create function public.inbox_desk_save(p_id uuid,p_revision integer,p_stage text,p_due timestamptz,p_note text) returns integer language plpgsql security definer set search_path='' as $$declare d public.portal_inbox_desk;begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 -- Message lock serializes first insertion as well as later optimistic edits.
 perform 1 from public.portal_inbox_messages where id=p_id for update;
 select * into d from public.portal_inbox_desk where message_id=p_id;
 if coalesce(d.revision,0)<>p_revision then raise exception 'Notes changed; refresh before saving';end if;
 if p_stage not in('action','waiting','done') or length(coalesce(p_note,''))>8000 then raise exception 'Invalid follow-up';end if;
 insert into public.portal_inbox_desk(message_id,stage,due_at,note,updated_by) values(p_id,p_stage,p_due,coalesce(p_note,''),auth.uid())
 on conflict(message_id) do update set stage=excluded.stage,due_at=excluded.due_at,note=excluded.note,updated_by=excluded.updated_by,revision=portal_inbox_desk.revision+1,updated_at=now() returning * into d;
 return d.revision;end$$;
create function public.inbox_contact_save(p_mailbox text,p_email text,p_revision integer,p_data jsonb) returns integer language plpgsql security definer set search_path='' as $$declare c public.portal_inbox_contacts;begin
 if not portal_private.inbox_mailbox_owner(p_mailbox) then raise exception 'Mailbox owner with MFA required';end if;
 if p_email<>lower(p_email) or not p_email=any(portal_private.inbox_addresses(array[p_email])) then raise exception 'Valid contact required';end if;
 perform 1 from public.portal_inbox_mailboxes where address=p_mailbox for update;
 select * into c from public.portal_inbox_contacts where mailbox=p_mailbox and email=p_email;
 if coalesce(c.revision,0)<>p_revision then raise exception 'Contact changed';end if;
 insert into public.portal_inbox_contacts(mailbox,email,name,greeting,relationship,language,style) values(p_mailbox,p_email,trim(coalesce(p_data->>'name','')),trim(coalesce(p_data->>'greeting','')),trim(coalesce(p_data->>'relationship','')),coalesce(p_data->>'language',''),trim(coalesce(p_data->>'style','')))
 on conflict(mailbox,email) do update set name=excluded.name,greeting=excluded.greeting,relationship=excluded.relationship,language=excluded.language,style=excluded.style,revision=portal_inbox_contacts.revision+1,updated_at=now() returning * into c;
 return c.revision;end$$;
create function public.inbox_search(p_mailbox text,p_query text default '',p_filter text default 'open',p_offset integer default 0,p_since timestamptz default null,p_until timestamptz default null,p_files boolean default false) returns jsonb language plpgsql stable security definer set search_path='' as $$declare own boolean;begin
 if not portal_private.crm_internal() then raise exception 'Employee with MFA required';end if;own:=portal_private.inbox_mailbox_owner(p_mailbox);
 if not own and not(p_mailbox='info@nexint.eu' and exists(select 1 from public.portal_inbox_messages where mailbox=p_mailbox and assigned_to=auth.uid())) then raise exception 'Mailbox not accessible';end if;
 if length(p_query)>200 or p_offset<0 or p_offset>100000 then raise exception 'Invalid search';end if;
 return jsonb_build_object('messages',coalesce((select jsonb_agg(x.row order by x.at desc) from (
 select (to_jsonb(m)-'body'-'draft_body'-'ai_lease')||jsonb_build_object('followup',to_jsonb(d),'has_files',exists(select 1 from public.portal_inbox_attachments a where a.message_id=m.id)) row,m.received_at at
 from public.portal_inbox_messages m left join public.portal_inbox_desk d on d.message_id=m.id
 where m.mailbox=p_mailbox and (own or m.assigned_to=auth.uid())
 and (p_since is null or m.received_at>=p_since) and (p_until is null or m.received_at<p_until)
 and (not p_files or exists(select 1 from public.portal_inbox_attachments a where a.message_id=m.id) or exists(select 1 from public.portal_inbox_outgoing_files f where f.message_id=m.id))
 and (p_query='' or strpos(lower(concat_ws(' ',m.sender,m.sender_name,m.subject,m.body,m.draft_body,m.draft_to,array_to_string(m.received_cc,' '),array_to_string(m.draft_cc,' '))),lower(p_query))>0
 or exists(select 1 from public.portal_inbox_attachments a where a.message_id=m.id and strpos(lower(a.name),lower(p_query))>0))
 and case p_filter when 'all' then true when 'open' then m.status not in('sent','closed') and not('internal_notification'=any(m.flags)) and coalesce(d.stage,'action')<>'done'
 when 'today' then d.due_at<date_trunc('day',now())+interval '1 day' and d.stage<>'done'
 when 'overdue' then d.due_at<now() and d.stage<>'done' when 'waiting' then d.stage='waiting' when 'done' then d.stage='done' or m.status='closed'
 else m.status=p_filter end order by m.received_at desc limit 51 offset p_offset)x),'[]'::jsonb));end$$;
create function public.inbox_thread(p_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$declare m public.portal_inbox_messages;begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;select * into m from public.portal_inbox_messages where id=p_id;
 return coalesce((with recursive chain as (
 select m.id id union select x.id from chain c join public.portal_inbox_messages y on y.id=c.id
 join public.portal_inbox_messages x on x.parent_id=y.id or x.id=y.parent_id or x.message_id=any(y.reference_ids) or y.message_id=any(x.reference_ids)
 or exists(select 1 from public.portal_inbox_outbox j where j.message_id=y.id and j.smtp_message_id=any(x.reference_ids))
 or exists(select 1 from public.portal_inbox_outbox j where j.message_id=x.id and j.smtp_message_id=any(y.reference_ids))
 where x.mailbox=m.mailbox and portal_private.inbox_allowed(x.id)
 ), rows as (
 select x.id::text key,x.id message_id,'incoming' direction,x.received_at at,x.sender,x.subject,x.body,x.status,null::jsonb recipients from public.portal_inbox_messages x join chain c on c.id=x.id where not('outgoing_draft'=any(x.flags))
 union all select j.id::text,j.message_id,'outgoing',coalesce(j.sent_at,j.approved_at),j.payload->>'from',j.payload->>'subject',j.payload->>'body',j.state,
 jsonb_build_object('to',j.payload->>'to','cc',j.payload->'cc')||case when portal_private.inbox_owns_message(j.message_id) then jsonb_build_object('bcc',j.payload->'bcc') else '{}'::jsonb end
 from public.portal_inbox_outbox j join chain c on c.id=j.message_id where j.state in('sent','delivery_uncertain')
 ) select jsonb_agg(to_jsonb(rows) order by at) from (select * from rows order by at desc limit 100)rows),'[]'::jsonb);end$$;
create function public.inbox_store_thread(p_id uuid,p_references text[]) returns void language plpgsql security definer set search_path='' as $$begin
 update public.portal_inbox_messages set thread_headers_imported=true,reference_ids=array(select distinct x from unnest(p_references) x where x ~ '^<[^<>[:space:]]{1,240}>$' limit 100) where id=p_id;
 update public.portal_inbox_desk d set stage='action',due_at=null,revision=d.revision+1,updated_at=now()
 where d.stage='waiting' and exists(select 1 from public.portal_inbox_messages incoming join public.portal_inbox_messages previous on previous.id=d.message_id and previous.mailbox=incoming.mailbox
 where incoming.id=p_id and incoming.received_at>d.updated_at and (previous.message_id=any(incoming.reference_ids) or exists(select 1 from public.portal_inbox_outbox j where j.message_id=previous.id and j.smtp_message_id=any(incoming.reference_ids))));

end$$;
create function public.inbox_compose(p_mailbox text,p_to text,p_subject text,p_language text,p_source uuid default null,p_forward boolean default false) returns uuid language plpgsql security definer set search_path='' as $$declare mid uuid:=gen_random_uuid();m public.portal_inbox_messages;txt text:='';ref text;begin
 if not portal_private.inbox_mailbox_owner(p_mailbox) then raise exception 'Mailbox owner with MFA required';end if;
 if p_to=p_mailbox or cardinality(portal_private.inbox_addresses(array[p_to]))<>1 or length(trim(p_subject)) not between 1 and 200 or p_subject ~ '[\r\n]' or p_language not in('nl','en','de','es','ar') then raise exception 'Valid recipient, subject and language required';end if;
 if p_source is not null then
 if not portal_private.inbox_owns_message(p_source) then raise exception 'Source not accessible';end if;select * into m from public.portal_inbox_messages where id=p_source;
 if m.mailbox<>p_mailbox then raise exception 'Mailbox mismatch';end if;
 if p_forward then txt:=E'\n\n---------- Forwarded message ----------\nFrom: '||m.sender||E'\nSubject: '||m.subject||E'\n\n'||left(m.body,10000);else select smtp_message_id into ref from public.portal_inbox_outbox where message_id=p_source and state='sent' order by sent_at desc limit 1;ref:=coalesce(ref,m.message_id);end if;
 end if;
 insert into public.portal_inbox_messages(id,mailbox,uid_validity,imap_uid,sender,subject,body,flags,status,draft_to,draft_subject,draft_body,draft_language,parent_id,message_id,reference_ids,cc_initialized)
 values(mid,p_mailbox,'portal:'||mid,1,case when p_source is not null then m.sender else p_mailbox end,trim(p_subject),case when p_source is not null then m.body else '' end,array['outgoing_draft'],'draft',lower(p_to),trim(p_subject),txt,p_language,case when not p_forward then p_source else null end,ref,case when ref is null then '{}'::text[] else array[ref] end,true);
 insert into portal_private.inbox_events(message_id,actor,event) values(mid,auth.uid(),case when p_forward then 'forward_draft_created' else 'outgoing_draft_created' end);
 return mid;end$$;
create function public.inbox_outgoing_file_add(p_id uuid,p_revision integer,p_name text,p_mime text,p_bytes integer,p_path text,p_hash text) returns integer language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;begin
 if not portal_private.inbox_owns_message(p_id) then raise exception 'Mailbox owner required';end if;select * into m from public.portal_inbox_messages where id=p_id for update;
 if m.revision<>p_revision or m.status in('sending','sent','closed','delivery_uncertain') then raise exception 'Draft changed';end if;
 if p_path not like p_id::text||'/outgoing/%' or p_path ~ '\.\.' or (select coalesce(sum(bytes),0) from public.portal_inbox_outgoing_files where message_id=p_id)+p_bytes>15000000 or (select count(*) from public.portal_inbox_outgoing_files where message_id=p_id)>=10 then raise exception 'Attachment limit exceeded';end if;
 insert into public.portal_inbox_outgoing_files(message_id,name,mime_type,bytes,object_path,sha256) values(p_id,p_name,p_mime,p_bytes,p_path,p_hash);
 update public.portal_inbox_messages set revision=revision+1,updated_at=now() where id=p_id returning revision into p_revision;return p_revision;end$$;
create function public.inbox_outgoing_file_remove(p_id uuid,p_file uuid,p_revision integer) returns integer language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;begin
 if not portal_private.inbox_owns_message(p_id) then raise exception 'Mailbox owner required';end if;select * into m from public.portal_inbox_messages where id=p_id for update;
 if m.revision<>p_revision or m.status in('sending','sent','closed','delivery_uncertain') then raise exception 'Draft changed';end if;
 delete from public.portal_inbox_outgoing_files where message_id=p_id and id=p_file;
 if not found then raise exception 'Attachment unavailable';end if;
 update public.portal_inbox_messages set revision=revision+1,updated_at=now() where id=p_id returning revision into p_revision;return p_revision;end$$;
create function public.inbox_analysis_save(p_id uuid,p_attachment uuid,p_actor uuid,p_result jsonb) returns void language plpgsql security definer set search_path='' as $$begin
 if not exists(select 1 from public.portal_inbox_attachments a join public.portal_inbox_messages m on m.id=a.message_id where a.id=p_attachment and a.message_id=p_id) then raise exception 'Attachment unavailable';end if;
 insert into public.portal_inbox_analyses(message_id,attachment_id,actor,result) values(p_id,p_attachment,p_actor,p_result);end$$;

CREATE OR REPLACE FUNCTION public.inbox_approve_send(p_id uuid, p_revision integer, p_confirm boolean DEFAULT false)
 RETURNS jsonb
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$declare signature text;m public.portal_inbox_messages;j public.portal_inbox_outbox;content jsonb;job uuid:=gen_random_uuid();begin
 if not portal_private.inbox_owns_message(p_id) or p_confirm is distinct from true then raise exception 'Only this mailbox owner can explicitly approve this exact reply';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.revision<>p_revision or m.status<>'awaiting_approval' or nullif(trim(m.draft_body),'') is null then raise exception 'Save and review this exact draft before approval';end if;
 if not portal_private.inbox_mailbox_send(m.mailbox) then raise exception 'Draft-only mode: sending disabled';end if;
 if m.mailbox in('jp@kolfoort.com','jpk@nexint.eu') then select png_base64 into signature from public.commission_assets where name='signature';if signature is null then raise exception 'Saved JP signature required';end if;end if;
 content:=jsonb_build_object('from',m.mailbox,'to',m.draft_to,'subject',m.draft_subject,'body',m.draft_body,'language',m.draft_language,'ai_assisted',m.ai_assisted,'cc',m.draft_cc,'bcc',m.draft_bcc,'in_reply_to',case when m.message_id ~ '^<[^<>[:space:]]{1,240}>$' then m.message_id else null end,'template_version',6,'brand',case when m.mailbox='jp@kolfoort.com' then 'kolfoort' else 'nexora' end);
 content:=content||jsonb_build_object('signature_png',signature,'attachments',coalesce((select jsonb_agg(to_jsonb(f)-'created_at') from public.portal_inbox_outgoing_files f where message_id=p_id),'[]'::jsonb));
 insert into public.portal_inbox_outbox(id,message_id,approved_revision,approved_by,payload,digest,smtp_message_id) values(job,p_id,m.revision,auth.uid(),content,encode(sha256(convert_to(content::text,'UTF8')),'hex'),'<inbox-'||job||'@'||split_part(m.mailbox,'@',2)||'>') returning * into j;
 update public.portal_inbox_messages set status='sending',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_id,auth.uid(),'exact_reply_approved',jsonb_build_object('revision',m.revision,'job',job,'digest',j.digest,'mailbox',m.mailbox));return jsonb_build_object('id',job);
end;$function$;


do $$declare r record;begin for r in select p.oid::regprocedure sig,p.proname n from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in('inbox_desk_get','inbox_desk_save','inbox_contact_save','inbox_search','inbox_thread','inbox_store_thread','inbox_compose','inbox_outgoing_file_add','inbox_outgoing_file_remove','inbox_analysis_save') loop
 execute format('revoke all on function %s from public,anon,authenticated,service_role',r.sig);
 execute format('grant execute on function %s to %I',r.sig,case when r.n in('inbox_store_thread','inbox_analysis_save') then 'service_role' else 'authenticated' end);
 end loop;end$$;
create function public.inbox_contact_context(p_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 return (select jsonb_build_object('name',c.name,'greeting',c.greeting,'relationship',c.relationship,'language',c.language,'style',c.style)
 from public.portal_inbox_messages m join public.portal_inbox_contacts c on c.mailbox=m.mailbox and c.email=case when 'outgoing_draft'=any(m.flags) then m.draft_to else coalesce(nullif(m.reply_to,''),m.sender) end where m.id=p_id);
end$$;
create function public.inbox_dossier_link(p_id uuid,p_revision integer,p_company uuid,p_deal uuid) returns void language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;begin
 if not portal_private.inbox_owns_message(p_id) then raise exception 'Mailbox owner required';end if;
 if p_company is not null and not portal_private.crm_company_allowed(p_company) then raise exception 'Company not accessible';end if;
 if p_deal is not null and not exists(select 1 from public.portal_crm_items d where d.id=p_deal and d.kind in('deal','lead') and not d.archived and d.company_id is not distinct from p_company and portal_private.crm_item_allowed(d.company_id,d.department,d.kind)) then raise exception 'Deal not accessible';end if;
 perform 1 from public.portal_inbox_messages where id=p_id for update;
 if coalesce((select revision from public.portal_inbox_desk where message_id=p_id),0)<>p_revision then raise exception 'Dossier changed';end if;
 insert into public.portal_inbox_desk(message_id,company_id,deal_id,updated_by) values(p_id,p_company,p_deal,auth.uid()) on conflict(message_id) do update set company_id=excluded.company_id,deal_id=excluded.deal_id,revision=portal_inbox_desk.revision+1,updated_by=auth.uid(),updated_at=now();
 -- Linking never copies private mail into a shared CRM record or grants mailbox access.
end$$;
create function public.inbox_attachment_context(p_id uuid,p_attachment uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.inbox_owns_message(p_id) then raise exception 'Mailbox owner required';end if;
 return (select to_jsonb(a) from public.portal_inbox_attachments a where a.id=p_attachment and a.message_id=p_id);
end$$;
revoke all on function public.inbox_contact_context(uuid),public.inbox_dossier_link(uuid,integer,uuid,uuid),public.inbox_attachment_context(uuid,uuid) from public,anon,authenticated,service_role;
grant execute on function public.inbox_contact_context(uuid) to service_role;
grant execute on function public.inbox_dossier_link(uuid,integer,uuid,uuid),public.inbox_attachment_context(uuid,uuid) to authenticated;

create function public.inbox_thread_backfill(p_mailbox text,p_validity text) returns jsonb language sql stable security definer set search_path='' as $$select coalesce(jsonb_agg(jsonb_build_object('id',id,'uid',imap_uid)),'[]'::jsonb) from (select id,imap_uid from public.portal_inbox_messages where mailbox=p_mailbox and uid_validity=p_validity and not thread_headers_imported and not('outgoing_draft'=any(flags)) order by received_at desc limit 25)m$$;
revoke all on function public.inbox_thread_backfill(text,text) from public,anon,authenticated,service_role;
grant execute on function public.inbox_thread_backfill(text,text) to service_role;
