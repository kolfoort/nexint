-- Info@ intake only. No relation/deal is required and no outgoing worker is scheduled.
create table public.portal_inbox_settings (
 id boolean primary key default true check(id), mailbox text not null default 'info@nexint.eu' check(mailbox='info@nexint.eu'),
 approver uuid not null default '1df95ca6-aae3-495b-831d-4fec872e0ba9', send_enabled boolean not null default false,
 sync_enabled boolean not null default false, uid_validity text, last_uid bigint not null default 0,
 last_sync_at timestamptz, last_error text, updated_at timestamptz not null default now()
);
insert into public.portal_inbox_settings(id) values(true);
create table public.portal_inbox_messages (
 id uuid primary key default gen_random_uuid(), mailbox text not null default 'info@nexint.eu' check(mailbox='info@nexint.eu'),
 uid_validity text not null, imap_uid bigint not null check(imap_uid>0), message_id text, sender text not null,
 sender_name text not null default '', reply_to text, subject text not null default '', body text not null default '',
 received_at timestamptz not null default now(), imported_at timestamptz not null default now(), flags text[] not null default '{}',
 status text not null default 'new' check(status in('new','draft','awaiting_approval','sending','sent','closed','delivery_uncertain')),
 revision integer not null default 1, category text, summary text, draft_to text, draft_subject text, draft_body text,
 draft_language text not null default 'en' check(draft_language in('nl','en','de','es','ar')), ai_assisted boolean not null default false,
 assigned_to uuid, company_id uuid references public.portal_companies(id),
 ai_lease uuid, ai_started_at timestamptz, updated_at timestamptz not null default now(),
 unique(mailbox,uid_validity,imap_uid)
);
create table public.portal_inbox_attachments (
 id uuid primary key default gen_random_uuid(), message_id uuid not null references public.portal_inbox_messages(id),
 name text not null, mime_type text not null, bytes integer not null check(bytes between 0 and 15000000),
 object_path text not null unique, sha256 text not null, unique(message_id,sha256,name)
);
create table public.portal_inbox_outbox (
 id uuid primary key default gen_random_uuid(), message_id uuid not null references public.portal_inbox_messages(id),
 approved_revision integer not null, approved_by uuid not null, approved_at timestamptz not null default now(),
 payload jsonb not null, digest text not null, state text not null default 'queued' check(state in('queued','sending','sent','delivery_uncertain','cancelled')),
 lease uuid, smtp_message_id text not null unique, sent_at timestamptz, sent_copy_saved boolean not null default false,
 unique(message_id,approved_revision)
);
create table portal_private.inbox_events(id bigint generated always as identity primary key,message_id uuid,actor uuid,event text not null,details jsonb not null default '{}',created_at timestamptz not null default now());
create table portal_private.inbox_worker_tokens(token_hash text primary key,expires_at timestamptz not null,claimed_at timestamptz);
create index on public.portal_inbox_messages(status,received_at desc);
create index on public.portal_inbox_messages(assigned_to);
do $$declare t text;begin foreach t in array array['portal_inbox_settings','portal_inbox_messages','portal_inbox_attachments','portal_inbox_outbox'] loop execute format('alter table public.%I enable row level security',t);execute format('revoke all on public.%I from public,anon,authenticated,service_role',t);end loop;end$$;
alter table portal_private.inbox_events enable row level security;
alter table portal_private.inbox_worker_tokens enable row level security;
revoke all on portal_private.inbox_events,portal_private.inbox_worker_tokens from public,anon,authenticated,service_role;
create function portal_private.inbox_owner() returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.is_active() and portal_private.is_admin() and portal_private.session_mfa_allowed() and exists(select 1 from public.portal_inbox_settings where approver=auth.uid());
$$;
create function portal_private.inbox_allowed(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.inbox_owner() or (portal_private.crm_internal() and exists(select 1 from public.portal_inbox_messages m where m.id=p_id and m.assigned_to=auth.uid()));
$$;
create function public.inbox_state() returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not portal_private.crm_internal() then raise exception 'Active Nexora employee with MFA required';end if;
 return jsonb_build_object('owner',portal_private.inbox_owner(),'settings',case when portal_private.inbox_owner() then (select to_jsonb(s) from public.portal_inbox_settings s) else '{}'::jsonb end,
 'messages',coalesce((select jsonb_agg(to_jsonb(m) - 'body' - 'draft_body' - 'ai_lease' order by m.received_at desc) from (select * from public.portal_inbox_messages where portal_private.inbox_owner() or assigned_to=auth.uid() order by received_at desc limit 200)m),'[]'::jsonb),
 'staff',case when portal_private.inbox_owner() then coalesce((select jsonb_agg(jsonb_build_object('id',m.user_id,'name',coalesce(s.display_name,m.email))) from public.portal_members m left join public.portal_staff s on s.user_id=m.user_id where m.active and (m.is_admin or (m.is_staff and s.active and s.role='sales_operations'))),'[]'::jsonb) else '[]'::jsonb end);
end;$$;
create function public.inbox_message(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 return jsonb_build_object('message',(select to_jsonb(m)-'ai_lease' from public.portal_inbox_messages m where id=p_id),
 'outbox',case when portal_private.inbox_owner() then coalesce((select jsonb_agg(jsonb_build_object('id',j.id,'state',j.state,'approved_at',j.approved_at,'sent_copy_saved',j.sent_copy_saved)) from public.portal_inbox_outbox j where j.message_id=p_id),'[]'::jsonb) else '[]'::jsonb end,
 'attachments',coalesce((select jsonb_agg(to_jsonb(a)-'object_path') from public.portal_inbox_attachments a where message_id=p_id),'[]'::jsonb),
 'history',coalesce((select jsonb_agg(to_jsonb(e) order by e.created_at desc) from portal_private.inbox_events e where message_id=p_id),'[]'::jsonb));
end;$$;
create function public.inbox_save_draft(p_id uuid,p_revision integer,p_to text,p_subject text,p_body text,p_language text,p_assigned uuid default null) returns integer language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;
begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if m.revision<>p_revision or m.status in('sending','sent','delivery_uncertain','closed') then raise exception 'Record changed or delivery locked; refresh';end if;
 if p_to !~ '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}$' or length(p_to)>254 or p_to ~ '[\r\n]' or lower(p_to)='info@nexint.eu' then raise exception 'Valid external recipient required';end if;
 if length(trim(p_subject)) not between 1 and 200 or p_subject ~ '[\r\n]' or length(trim(p_body)) not between 1 and 12000 or p_language not in('nl','en','de','es','ar') then raise exception 'Complete reply required';end if;
 if p_assigned is distinct from m.assigned_to and not portal_private.inbox_owner() then raise exception 'Only JP can assign intake';end if;
 if p_assigned is not null and not exists(select 1 from public.portal_members a left join public.portal_staff s on s.user_id=a.user_id where a.user_id=p_assigned and a.active and (a.is_admin or (a.is_staff and s.active and s.role='sales_operations'))) then raise exception 'Active employee required';end if;
 update public.portal_inbox_messages set draft_to=lower(p_to),draft_subject=trim(p_subject),draft_body=trim(p_body),draft_language=p_language,assigned_to=p_assigned,status='awaiting_approval',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event) values(p_id,auth.uid(),'draft_saved_approval_required');
 return m.revision+1;
end;$$;
create function public.inbox_close(p_id uuid,p_revision integer) returns void language plpgsql security definer set search_path='' as $$
begin
 if not portal_private.inbox_owner() then raise exception 'JP approval account required';end if;
 update public.portal_inbox_messages set status='closed',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id and revision=p_revision and status not in('sending','delivery_uncertain');
 if not found then raise exception 'Record changed or delivery locked';end if;
 insert into portal_private.inbox_events(message_id,actor,event) values(p_id,auth.uid(),'closed_without_email');
end;$$;
create function public.inbox_cancel_queued(p_id uuid,p_revision integer) returns void language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;begin
 if not portal_private.inbox_owner() then raise exception 'JP approval account required';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.revision<>p_revision or m.status<>'sending' then raise exception 'Message changed';end if;
 -- Same message-then-outbox lock order as delivery. A claimed send cannot be cancelled.
 update public.portal_inbox_outbox set state='cancelled' where message_id=p_id and state='queued';
 if not found then raise exception 'Delivery already claimed; manual review required';end if;
 update public.portal_inbox_messages set status='awaiting_approval',revision=revision+1,updated_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event) values(p_id,auth.uid(),'queued_approval_cancelled');
end;$$;
create function public.inbox_configure(p_sync boolean,p_send boolean,p_confirm boolean default false) returns void language plpgsql security definer set search_path='' as $$
begin
 if not portal_private.inbox_owner() or p_confirm is distinct from true then raise exception 'Explicit JP confirmation with MFA required';end if;
 update public.portal_inbox_settings set sync_enabled=p_sync,send_enabled=p_send,updated_at=now() where id=true;
 insert into portal_private.inbox_events(actor,event,details) values(auth.uid(),'mode_changed',jsonb_build_object('sync',p_sync,'approved_sending',p_send));
end;$$;
create function public.inbox_approve_send(p_id uuid,p_revision integer,p_confirm boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;j public.portal_inbox_outbox;content jsonb;job uuid:=gen_random_uuid();
begin
 if not portal_private.inbox_owner() or p_confirm is distinct from true then raise exception 'Only JP can explicitly approve this exact reply';end if;
 if not exists(select 1 from public.portal_inbox_settings where send_enabled) then raise exception 'Draft-only mode: sending disabled';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.revision<>p_revision or m.status<>'awaiting_approval' or nullif(trim(m.draft_body),'') is null then raise exception 'Save and review this exact draft before approval';end if;
 content:=jsonb_build_object('from','info@nexint.eu','to',m.draft_to,'subject',m.draft_subject,'body',m.draft_body,'language',m.draft_language,'ai_assisted',m.ai_assisted,'in_reply_to',case when m.message_id ~ '^<[^<>[:space:]]{1,240}>$' then m.message_id else null end,'template_version',1);
 insert into public.portal_inbox_outbox(id,message_id,approved_revision,approved_by,payload,digest,smtp_message_id) values(job,p_id,m.revision,auth.uid(),content,encode(sha256(convert_to(content::text,'UTF8')),'hex'),'<inbox-'||job||'@nexint.eu>') returning * into j;
 update public.portal_inbox_messages set status='sending',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_id,auth.uid(),'exact_reply_approved',jsonb_build_object('revision',m.revision,'job',job,'digest',j.digest));
 return jsonb_build_object('id',job);
end;$$;
-- Service-only intake and delivery RPCs. No browser may ingest messages or claim a send.
create function public.inbox_service_context() returns jsonb language sql stable security definer set search_path='' as $$select to_jsonb(s) from public.portal_inbox_settings s$$;
create function public.inbox_import(p_uid_validity text,p_uid bigint,p_sender text,p_name text,p_reply text,p_subject text,p_body text,p_message_id text,p_received timestamptz,p_flags text[]) returns uuid language plpgsql security definer set search_path='' as $$
declare result uuid;begin
 if length(p_body)>300000 or length(p_subject)>1000 or p_sender ~ '[\r\n]' then raise exception 'Message outside intake limits';end if;
 insert into public.portal_inbox_messages(uid_validity,imap_uid,sender,sender_name,reply_to,subject,body,message_id,received_at,flags) values(p_uid_validity,p_uid,lower(p_sender),left(p_name,200),p_reply,p_subject,p_body,p_message_id,p_received,p_flags) on conflict(mailbox,uid_validity,imap_uid) do nothing returning id into result;
 if result is null then select id into result from public.portal_inbox_messages where uid_validity=p_uid_validity and imap_uid=p_uid;else insert into portal_private.inbox_events(message_id,event) values(result,'received_info_mailbox');end if;
 return result;
end;$$;
create function public.inbox_sync_finished(p_validity text,p_uid bigint,p_error text default null) returns void language plpgsql security definer set search_path='' as $$begin update public.portal_inbox_settings set uid_validity=p_validity,last_uid=case when uid_validity=p_validity then greatest(last_uid,p_uid) else p_uid end,last_sync_at=now(),last_error=case when p_error is null then null else 'Mailbox sync needs attention' end where id=true;end;$$;
create function public.inbox_store_attachment(p_message uuid,p_name text,p_mime text,p_bytes integer,p_path text,p_hash text) returns void language plpgsql security definer set search_path='' as $$begin
 if p_path not like p_message::text||'/%' or p_hash !~ '^[a-f0-9]{64}$' then raise exception 'Invalid attachment';end if;
 insert into public.portal_inbox_attachments(message_id,name,mime_type,bytes,object_path,sha256) values(p_message,left(p_name,200),left(p_mime,120),p_bytes,p_path,p_hash) on conflict(message_id,sha256,name) do nothing;
end;$$;
create function public.inbox_attachment_path(p_attachment uuid) returns text language plpgsql security definer set search_path='' as $$declare a public.portal_inbox_attachments;begin select * into a from public.portal_inbox_attachments where id=p_attachment;if not found or not portal_private.inbox_allowed(a.message_id) then raise exception 'Attachment not accessible';end if;return a.object_path;end;$$;
create function public.inbox_claim_ai(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;token uuid:=gen_random_uuid();begin
 if (select count(*) from portal_private.inbox_events where event='ai_draft_started' and created_at>now()-interval '1 day')>=30 then raise exception 'Daily AI intake limit reached';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.status<>'new' or cardinality(m.flags)>0 or (m.ai_lease is not null and m.ai_started_at>now()-interval '5 minutes') then raise exception 'Message requires manual review or already drafted';end if;
 update public.portal_inbox_messages set ai_lease=token,ai_started_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,event) values(p_id,'ai_draft_started');
 return to_jsonb(m)||jsonb_build_object('ai_lease',token);
end;$$;
create function public.inbox_finish_ai(p_id uuid,p_lease uuid,p_revision integer,p_result jsonb) returns void language plpgsql security definer set search_path='' as $$begin
 if coalesce(p_result->>'language','') not in('nl','en','de','es','ar') or length(coalesce(p_result->>'body','')) not between 1 and 12000 or length(coalesce(p_result->>'subject','')) not between 1 and 200 or (p_result->>'subject') ~ '[\r\n]' or coalesce(p_result->>'category','') not in('trade_enquiry','supplier_offer','broker_intro','general','unsolicited') then raise exception 'Invalid AI draft';end if;
 update public.portal_inbox_messages set category=p_result->>'category',summary=left(p_result->>'summary',1200),draft_to=sender,draft_subject=p_result->>'subject',draft_body=p_result->>'body',draft_language=p_result->>'language',ai_assisted=true,status='draft',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id and status='new' and revision=p_revision and ai_lease=p_lease;
 if not found then raise exception 'Message changed; AI result discarded';end if;
 insert into portal_private.inbox_events(message_id,event) values(p_id,'ai_draft_ready_not_approved');
end;$$;
create function public.inbox_ai_candidates() returns jsonb language sql stable security definer set search_path='' as $$select coalesce(jsonb_agg(id),'[]'::jsonb) from (select id from public.portal_inbox_messages where status='new' and cardinality(flags)=0 and (ai_lease is null or ai_started_at<now()-interval '5 minutes') order by received_at desc limit 3)m$$;
create function public.inbox_claim_send(p_id uuid,p_actor uuid) returns jsonb language plpgsql security definer set search_path='' as $$declare j public.portal_inbox_outbox;m public.portal_inbox_messages;begin
 select * into j from public.portal_inbox_outbox where id=p_id;
 if not found then raise exception 'Approved reply unavailable';end if;
 select * into m from public.portal_inbox_messages where id=j.message_id for update;
 select * into j from public.portal_inbox_outbox where id=p_id for update;
 if not found or j.state<>'queued' or j.approved_by<>p_actor or not exists(select 1 from public.portal_inbox_settings s join public.portal_members a on a.user_id=s.approver where s.send_enabled and a.user_id=p_actor and a.active and a.is_admin) then raise exception 'Approved reply unavailable';end if;
 select * into m from public.portal_inbox_messages where id=j.message_id for update;
 if m.status<>'sending' or j.digest<>encode(sha256(convert_to(j.payload::text,'UTF8')),'hex') then raise exception 'Approval integrity check failed';end if;
 update public.portal_inbox_outbox set state='sending',lease=gen_random_uuid() where id=p_id returning * into j;
 return to_jsonb(j);
end;$$;
create function public.inbox_finish_send(p_id uuid,p_lease uuid,p_sent boolean,p_copy boolean default false) returns void language plpgsql security definer set search_path='' as $$declare j public.portal_inbox_outbox;begin
 update public.portal_inbox_outbox set state=case when p_sent then 'sent' else 'delivery_uncertain' end,sent_at=case when p_sent then now() else null end,sent_copy_saved=p_copy where id=p_id and lease=p_lease and state='sending' returning * into j;
 if not found then raise exception 'Delivery already finalized or lease changed';end if;
 update public.portal_inbox_messages set status=case when p_sent then 'sent' else 'delivery_uncertain' end,updated_at=now() where id=j.message_id;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(j.message_id,j.approved_by,case when p_sent then 'approved_reply_sent' else 'delivery_uncertain_no_retry' end,jsonb_build_object('job',p_id,'sent_copy_saved',p_copy));
end;$$;
create function public.inbox_claim_worker(p_token text) returns boolean language plpgsql security definer set search_path='' as $$begin update portal_private.inbox_worker_tokens set claimed_at=now() where token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex') and expires_at>now() and claimed_at is null;return found;end;$$;
create function portal_private.inbox_dispatch() returns void language plpgsql security definer set search_path='' as $$declare token text:=gen_random_uuid()::text||gen_random_uuid()::text;begin
 if not exists(select 1 from public.portal_inbox_settings where sync_enabled) then return;end if;
 delete from portal_private.inbox_worker_tokens where expires_at<now()-interval '1 day';
 insert into portal_private.inbox_worker_tokens values(encode(sha256(convert_to(token,'UTF8')),'hex'),now()+interval '4 minutes',null);
 perform net.http_post(url:='https://inndqvdryjiupfzkzsdl.supabase.co/functions/v1/inbox',headers:='{"Content-Type":"application/json"}'::jsonb,body:=jsonb_build_object('action','sync','worker_token',token),timeout_milliseconds:=45000);
end;$$;
-- Privileges are explicit and survive even a permissive default EXECUTE grant.
do $$declare r record;begin
 for r in select p.oid::regprocedure sig,p.proname name,n.nspname ns from pg_proc p join pg_namespace n on n.oid=p.pronamespace where (n.nspname='public' and p.proname like 'inbox_%') or (n.nspname='portal_private' and p.proname like 'inbox_%') loop
  execute format('revoke all on function %s from public,anon,authenticated,service_role',r.sig);
  if r.ns='public' and r.name in('inbox_state','inbox_message','inbox_save_draft','inbox_close','inbox_configure','inbox_approve_send','inbox_attachment_path','inbox_cancel_queued') then execute format('grant execute on function %s to authenticated',r.sig);
  elsif r.ns='public' then execute format('grant execute on function %s to service_role',r.sig);end if;
 end loop;
end$$;
