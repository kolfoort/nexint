-- Separate platform administration from mailbox ownership. No personal mailbox is connected by default.
create table public.portal_inbox_mailboxes(
 address text primary key check(address in('info@nexint.eu','jpk@nexint.eu','jp@kolfoort.com')),
 owner_user_id uuid references public.portal_members(user_id),brand text not null check(brand in('nexora','kolfoort')),
 sync_enabled boolean not null default false,send_enabled boolean not null default false,
 uid_validity text,last_uid bigint not null default 0,last_sync_at timestamptz,last_error text,updated_at timestamptz not null default now()
);
alter table public.portal_inbox_mailboxes enable row level security;
revoke all on public.portal_inbox_mailboxes from public,anon,authenticated,service_role;
insert into public.portal_inbox_mailboxes(address,owner_user_id,brand,sync_enabled,send_enabled,uid_validity,last_uid,last_sync_at,last_error)
 select mailbox,approver,'nexora',sync_enabled,send_enabled,uid_validity,last_uid,last_sync_at,last_error from public.portal_inbox_settings;
insert into public.portal_inbox_mailboxes(address,owner_user_id,brand) values
 ('jpk@nexint.eu',(select user_id from public.portal_members where lower(email)='jpk@nexint.eu'),'nexora'),
 ('jp@kolfoort.com',(select user_id from public.portal_members where lower(email)='jpk@nexint.eu'),'kolfoort');
alter table public.portal_inbox_messages drop constraint portal_inbox_messages_mailbox_check;
alter table public.portal_inbox_messages add constraint portal_inbox_messages_mailbox_check check(mailbox in('info@nexint.eu','jpk@nexint.eu','jp@kolfoort.com'));
alter table portal_private.inbox_worker_tokens add column mailbox text not null default 'info@nexint.eu';
create function portal_private.inbox_mailbox_owner(p_mailbox text) returns boolean language sql stable security definer set search_path='' as $$select portal_private.is_active() and portal_private.is_admin() and portal_private.session_mfa_allowed() and exists(select 1 from public.portal_inbox_mailboxes where address=p_mailbox and owner_user_id=auth.uid())$$;
create function portal_private.inbox_owns_message(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.portal_inbox_messages where id=p_id and portal_private.inbox_mailbox_owner(mailbox))$$;
create or replace function portal_private.inbox_allowed(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$select exists(select 1 from public.portal_inbox_messages m where m.id=p_id and (portal_private.inbox_mailbox_owner(m.mailbox) or (m.mailbox='info@nexint.eu' and portal_private.crm_internal() and m.assigned_to=auth.uid())))$$;
create function portal_private.inbox_mailbox_sync(p_mailbox text) returns boolean language sql stable security definer set search_path='' as $$select case when p_mailbox='info@nexint.eu' then exists(select 1 from public.portal_inbox_settings where sync_enabled) else exists(select 1 from public.portal_inbox_mailboxes b join public.portal_members m on m.user_id=b.owner_user_id where b.address=p_mailbox and b.sync_enabled and m.active and m.is_admin) end$$;
create function portal_private.inbox_mailbox_send(p_mailbox text) returns boolean language sql stable security definer set search_path='' as $$select case when p_mailbox='info@nexint.eu' then exists(select 1 from public.portal_inbox_settings where send_enabled) else exists(select 1 from public.portal_inbox_mailboxes b join public.portal_members m on m.user_id=b.owner_user_id where b.address=p_mailbox and b.send_enabled and m.active and m.is_admin) end$$;
create function public.inbox_mailboxes() returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.crm_internal() then raise exception 'Active Nexora employee with MFA required';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('address',b.address,'brand',b.brand,'owner',portal_private.inbox_mailbox_owner(b.address)) order by b.address) from public.portal_inbox_mailboxes b where portal_private.inbox_mailbox_owner(b.address) or (b.address='info@nexint.eu' and exists(select 1 from public.portal_inbox_messages where mailbox=b.address and assigned_to=auth.uid()))),'[]'::jsonb);
end;$$;
create function public.inbox_mailbox_context(p_mailbox text) returns jsonb language plpgsql stable security definer set search_path='' as $$declare b public.portal_inbox_mailboxes;begin
 select * into b from public.portal_inbox_mailboxes where address=p_mailbox;if not found then raise exception 'Unknown mailbox';end if;
 if b.address='info@nexint.eu' then return (select to_jsonb(s)||jsonb_build_object('address',b.address,'brand',b.brand,'owner_user_id',b.owner_user_id) from public.portal_inbox_settings s);end if;
 return to_jsonb(b)||jsonb_build_object('mailbox',b.address,'approver',b.owner_user_id);
end;$$;
create function public.inbox_mailbox_state(p_mailbox text) returns jsonb language plpgsql stable security definer set search_path='' as $$declare own boolean;begin
 if not portal_private.crm_internal() then raise exception 'Active Nexora employee with MFA required';end if;
 own:=portal_private.inbox_mailbox_owner(p_mailbox);
 if not own and not(p_mailbox='info@nexint.eu' and exists(select 1 from public.portal_inbox_messages where mailbox=p_mailbox and assigned_to=auth.uid())) then raise exception 'Mailbox not accessible';end if;
 return jsonb_build_object('owner',own,'mailbox',p_mailbox,'settings',case when own then public.inbox_mailbox_context(p_mailbox) else '{}'::jsonb end,
 'messages',coalesce((select jsonb_agg(to_jsonb(m)-'body'-'draft_body'-'ai_lease' order by m.received_at desc) from (select * from public.portal_inbox_messages where mailbox=p_mailbox and (own or assigned_to=auth.uid()) order by received_at desc limit 200)m),'[]'::jsonb),
 'staff',case when own and p_mailbox='info@nexint.eu' then coalesce((select jsonb_agg(jsonb_build_object('id',m.user_id,'name',coalesce(s.display_name,m.email))) from public.portal_members m left join public.portal_staff s on s.user_id=m.user_id where m.active and (m.is_admin or(m.is_staff and s.active and s.role='sales_operations'))),'[]'::jsonb) else '[]'::jsonb end);
end;$$;
create or replace function public.inbox_state() returns jsonb language sql stable security definer set search_path='' as $$select public.inbox_mailbox_state('info@nexint.eu')$$;
create function public.inbox_mailbox_configure(p_mailbox text,p_sync boolean,p_send boolean,p_confirm boolean default false) returns void language plpgsql security definer set search_path='' as $$begin
 if not portal_private.inbox_mailbox_owner(p_mailbox) or p_confirm is distinct from true or p_sync is null or p_send is null then raise exception 'Mailbox owner with MFA and confirmation required';end if;
 if p_mailbox='info@nexint.eu' then perform public.inbox_configure(p_sync,p_send,p_confirm);return;end if;
 update public.portal_inbox_mailboxes set sync_enabled=p_sync,send_enabled=p_send,updated_at=now() where address=p_mailbox and owner_user_id=auth.uid();
 insert into portal_private.inbox_events(actor,event,details) values(auth.uid(),'mailbox_approval_mode_changed',jsonb_build_object('mailbox',p_mailbox,'sync',p_sync,'approved_sending',p_send));
end;$$;
create function public.inbox_import_mailbox(p_mailbox text,p_uid_validity text,p_uid bigint,p_sender text,p_name text,p_reply text,p_subject text,p_body text,p_message_id text,p_received timestamptz,p_flags text[]) returns uuid language plpgsql security definer set search_path='' as $$declare result uuid;begin
 if not portal_private.inbox_mailbox_sync(p_mailbox) then raise exception 'Mailbox intake disabled';end if;
 if length(p_body)>300000 or length(p_subject)>1000 or p_sender ~ '[\r\n]' then raise exception 'Message outside intake limits';end if;
 insert into public.portal_inbox_messages(mailbox,uid_validity,imap_uid,sender,sender_name,reply_to,subject,body,message_id,received_at,flags) values(p_mailbox,p_uid_validity,p_uid,lower(p_sender),left(p_name,200),p_reply,p_subject,p_body,p_message_id,p_received,p_flags) on conflict(mailbox,uid_validity,imap_uid) do nothing returning id into result;
 if result is null then select id into result from public.portal_inbox_messages where mailbox=p_mailbox and uid_validity=p_uid_validity and imap_uid=p_uid;else insert into portal_private.inbox_events(message_id,event) values(result,'received_owned_mailbox');end if;return result;
end;$$;
create function public.inbox_mailbox_checkpoint(p_mailbox text,p_validity text,p_uid bigint,p_error text default null) returns void language plpgsql security definer set search_path='' as $$begin
 if p_mailbox='info@nexint.eu' then perform public.inbox_sync_finished(p_validity,p_uid,p_error);return;end if;
 update public.portal_inbox_mailboxes set uid_validity=p_validity,last_uid=case when uid_validity=p_validity then greatest(last_uid,p_uid) else p_uid end,last_sync_at=now(),last_error=case when p_error is null then null else 'Mailbox sync needs attention' end where address=p_mailbox;
end;$$;
create function public.inbox_mailbox_recipient_backfill(p_mailbox text,p_validity text) returns jsonb language sql stable security definer set search_path='' as $$select coalesce(jsonb_agg(jsonb_build_object('id',id,'uid',imap_uid)),'[]'::jsonb) from (select id,imap_uid from public.portal_inbox_messages where mailbox=p_mailbox and uid_validity=p_validity and recipients_imported=false order by received_at desc limit 25)r$$;
create function public.inbox_mailbox_ai_candidates(p_mailbox text) returns jsonb language sql stable security definer set search_path='' as $$select coalesce(jsonb_agg(id),'[]'::jsonb) from (select id from public.portal_inbox_messages where mailbox=p_mailbox and status='new' and lower(sender)<>lower(mailbox) and cardinality(flags)=0 and (ai_lease is null or ai_started_at<now()-interval '5 minutes') order by received_at desc limit 3)m$$;
create function public.inbox_claim_mailbox_worker(p_token text,p_mailbox text) returns boolean language plpgsql security definer set search_path='' as $$begin update portal_private.inbox_worker_tokens set claimed_at=now() where token_hash=encode(sha256(convert_to(p_token,'UTF8')),'hex') and mailbox=p_mailbox and expires_at>now() and claimed_at is null;return found;end;$$;
create or replace function public.inbox_claim_worker(p_token text) returns boolean language sql security definer set search_path='' as $$select public.inbox_claim_mailbox_worker(p_token,'info@nexint.eu')$$;
create or replace function portal_private.inbox_dispatch() returns void language plpgsql security definer set search_path='' as $$declare token text;b record;begin
 delete from portal_private.inbox_worker_tokens where expires_at<now()-interval '1 day';
 for b in select address from public.portal_inbox_mailboxes where portal_private.inbox_mailbox_sync(address) loop
  token:=gen_random_uuid()::text||gen_random_uuid()::text;
  insert into portal_private.inbox_worker_tokens(token_hash,expires_at,mailbox) values(encode(sha256(convert_to(token,'UTF8')),'hex'),now()+interval '4 minutes',b.address);
  perform net.http_post(url:='https://inndqvdryjiupfzkzsdl.supabase.co/functions/v1/inbox',headers:='{"Content-Type":"application/json"}'::jsonb,body:=jsonb_build_object('action','sync','mailbox',b.address,'worker_token',token),timeout_milliseconds:=45000);
 end loop;
end;$$;
create or replace function public.inbox_message(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$
begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 return jsonb_build_object('message',(select to_jsonb(m)-'ai_lease' from public.portal_inbox_messages m where id=p_id),
 'outbox',case when portal_private.inbox_owns_message(p_id) then coalesce((select jsonb_agg(jsonb_build_object('id',j.id,'state',j.state,'approved_at',j.approved_at,'sent_copy_saved',j.sent_copy_saved)) from public.portal_inbox_outbox j where j.message_id=p_id),'[]'::jsonb) else '[]'::jsonb end,
 'attachments',coalesce((select jsonb_agg(to_jsonb(a)-'object_path') from public.portal_inbox_attachments a where message_id=p_id),'[]'::jsonb),
 'history',coalesce((select jsonb_agg(to_jsonb(e) order by e.created_at desc) from portal_private.inbox_events e where message_id=p_id),'[]'::jsonb));
end;$$;
create or replace function public.inbox_close(p_id uuid,p_revision integer) returns void language plpgsql security definer set search_path='' as $$
begin
 if not portal_private.inbox_owns_message(p_id) then raise exception 'JP approval account required';end if;
 update public.portal_inbox_messages set status='closed',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id and revision=p_revision and status not in('sending','delivery_uncertain');
 if not found then raise exception 'Record changed or delivery locked';end if;
 insert into portal_private.inbox_events(message_id,actor,event) values(p_id,auth.uid(),'closed_without_email');
end;$$;
create or replace function public.inbox_cancel_queued(p_id uuid,p_revision integer) returns void language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;begin
 if not portal_private.inbox_owns_message(p_id) then raise exception 'JP approval account required';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.revision<>p_revision or m.status<>'sending' then raise exception 'Message changed';end if;
 -- Same message-then-outbox lock order as delivery. A claimed send cannot be cancelled.
 update public.portal_inbox_outbox set state='cancelled' where message_id=p_id and state='queued';
 if not found then raise exception 'Delivery already claimed; manual review required';end if;
 update public.portal_inbox_messages set status='awaiting_approval',revision=revision+1,updated_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event) values(p_id,auth.uid(),'queued_approval_cancelled');
end;$$;
create or replace function public.inbox_claim_send(p_id uuid,p_actor uuid) returns jsonb language plpgsql security definer set search_path='' as $$declare j public.portal_inbox_outbox;m public.portal_inbox_messages;begin
 select * into j from public.portal_inbox_outbox where id=p_id;
 if not found then raise exception 'Approved reply unavailable';end if;
 select * into m from public.portal_inbox_messages where id=j.message_id for update;
 select * into j from public.portal_inbox_outbox where id=p_id for update;
 if not found or j.state<>'queued' or j.approved_by<>p_actor or not exists(select 1 from public.portal_inbox_mailboxes s join public.portal_members a on a.user_id=s.owner_user_id where s.address=m.mailbox and portal_private.inbox_mailbox_send(s.address) and a.user_id=p_actor and a.active and a.is_admin) then raise exception 'Approved reply unavailable';end if;
 select * into m from public.portal_inbox_messages where id=j.message_id for update;
 if m.status<>'sending' or j.digest<>encode(sha256(convert_to(j.payload::text,'UTF8')),'hex') then raise exception 'Approval integrity check failed';end if;
 update public.portal_inbox_outbox set state='sending',lease=gen_random_uuid() where id=p_id returning * into j;
 return to_jsonb(j);
end;$$;
create or replace function public.inbox_rewrite_versions(p_message uuid) returns jsonb language plpgsql security definer set search_path='' as $$begin
 if not portal_private.inbox_owns_message(p_message) then raise exception 'JP approval account with MFA required';end if;
 return coalesce((select jsonb_agg(to_jsonb(r)-'lease' order by r.created_at desc) from (select * from public.portal_inbox_rewrites where message_id=p_message and actor=auth.uid() order by created_at desc limit 10)r),'[]'::jsonb);
end;$$;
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
 if (select count(*) from portal_private.inbox_events where event in('ai_draft_started','ai_rewrite_started') and created_at>now()-interval '1 day')>=30 then raise exception 'Daily AI limit reached';end if;
 insert into public.portal_inbox_rewrites(id,message_id,actor,source_revision,instruction,working_draft,saved_draft) values(p_request,p_message,auth.uid(),m.revision,trim(p_instruction),working,jsonb_build_object('to',m.draft_to,'subject',m.draft_subject,'body',m.draft_body,'language',m.draft_language,'assigned',m.assigned_to,'ai_assisted',m.ai_assisted,'cc',m.draft_cc,'bcc',m.draft_bcc));
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_message,auth.uid(),'ai_rewrite_started',jsonb_build_object('rewrite',p_request,'source_revision',m.revision));
 return jsonb_build_object('id',p_request,'state','queued');
end;$$;
create or replace function public.inbox_apply_rewrite(p_id uuid,p_revision integer) returns integer language plpgsql security definer set search_path='' as $$
declare r public.portal_inbox_rewrites;m public.portal_inbox_messages;new_revision integer;
begin
 if not(portal_private.is_active() and portal_private.is_admin() and portal_private.session_mfa_allowed()) then raise exception 'JP approval account with MFA required';end if;
 select * into r from public.portal_inbox_rewrites where id=p_id;
 if not found then raise exception 'Rewrite unavailable';end if;
 select * into m from public.portal_inbox_messages where id=r.message_id for update;
 select * into r from public.portal_inbox_rewrites where id=p_id for update;
 if not portal_private.inbox_owns_message(r.message_id) or r.actor<>auth.uid() or r.state<>'ready' or m.revision<>p_revision or m.revision<>r.source_revision or m.status in('sending','sent','closed','delivery_uncertain') then raise exception 'Reply changed; this proposal cannot overwrite it';end if;
 new_revision:=public.inbox_save_reply(m.id,m.revision,r.working_draft->>'to',array(select jsonb_array_elements_text(coalesce(r.working_draft->'cc','[]'::jsonb))),array(select jsonb_array_elements_text(coalesce(r.working_draft->'bcc','[]'::jsonb))),r.result->>'subject',r.result->>'body',r.result->>'language',nullif(r.working_draft->>'assigned','')::uuid);
 update public.portal_inbox_messages set ai_assisted=true where id=m.id;
 update public.portal_inbox_rewrites set state='applied' where id=r.id;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(m.id,auth.uid(),'rewrite_applied_approval_required',jsonb_build_object('rewrite',r.id,'revision',new_revision));
 return new_revision;
end;$$;
create or replace function public.inbox_claim_rewrite(p_id uuid,p_actor uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare r public.portal_inbox_rewrites;m public.portal_inbox_messages;
begin
 select * into r from public.portal_inbox_rewrites where id=p_id;
 if not found then raise exception 'Rewrite unavailable';end if;
 select * into m from public.portal_inbox_messages where id=r.message_id for update;
 select * into r from public.portal_inbox_rewrites where id=p_id for update;
 if r.state<>'queued' or r.actor<>p_actor or m.revision<>r.source_revision or m.status in('sending','sent','closed','delivery_uncertain') or not exists(select 1 from public.portal_inbox_mailboxes s join public.portal_members a on a.user_id=s.owner_user_id where s.address=m.mailbox and a.user_id=p_actor and a.active and a.is_admin) then raise exception 'Rewrite changed or already processing';end if;
 update public.portal_inbox_rewrites set state='processing',lease=gen_random_uuid() where id=p_id returning * into r;
 return to_jsonb(r)||jsonb_build_object('source',jsonb_build_object('mailbox',m.mailbox,'subject',m.subject,'body',left(m.body,16000)));
end;$$;

do $$declare r record;begin
 for r in select p.oid::regprocedure sig,p.proname name from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in('inbox_mailboxes','inbox_mailbox_context','inbox_mailbox_state','inbox_mailbox_configure','inbox_import_mailbox','inbox_mailbox_checkpoint','inbox_mailbox_recipient_backfill','inbox_mailbox_ai_candidates','inbox_claim_mailbox_worker') loop
  execute format('revoke all on function %s from public,anon,authenticated,service_role',r.sig);
  if r.name in('inbox_mailboxes','inbox_mailbox_state','inbox_mailbox_configure') then execute format('grant execute on function %s to authenticated',r.sig);else execute format('grant execute on function %s to service_role',r.sig);end if;
 end loop;
end$$;
revoke all on function portal_private.inbox_mailbox_owner(text),portal_private.inbox_owns_message(uuid),portal_private.inbox_mailbox_sync(text),portal_private.inbox_mailbox_send(text) from public,anon,authenticated,service_role;
create or replace function public.inbox_save_reply(p_id uuid,p_revision integer,p_to text,p_cc text[],p_bcc text[],p_subject text,p_body text,p_language text,p_assigned uuid default null) returns integer language plpgsql security definer set search_path='' as $$declare mailbox_address text;cc text[];bcc text[];rev integer;begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 select mailbox into mailbox_address from public.portal_inbox_messages where id=p_id;
 cc:=array(select x from unnest(portal_private.inbox_addresses(p_cc)) x where x<>lower(p_to) and x<>mailbox_address);
 bcc:=array(select x from unnest(portal_private.inbox_addresses(p_bcc)) x where x<>lower(p_to) and x<>mailbox_address and not x=any(cc));
 if cardinality(cc)+cardinality(bcc)+1>50 then raise exception 'Maximum 50 recipients';end if;
 rev:=public.inbox_save_draft(p_id,p_revision,p_to,p_subject,p_body,p_language,p_assigned);
 update public.portal_inbox_messages set draft_cc=cc,draft_bcc=bcc,cc_initialized=true where id=p_id;
 return rev;
end;$$;
create or replace function public.inbox_store_recipients(p_id uuid,p_to text[],p_cc text[]) returns void language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;cc text[];begin
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.recipients_imported then return;end if;
 cc:=array(select x from unnest(portal_private.inbox_addresses(p_cc)) x where x<>m.mailbox and x<>lower(coalesce(m.draft_to,m.reply_to,m.sender)));
 update public.portal_inbox_messages set received_to=portal_private.inbox_addresses(p_to),received_cc=portal_private.inbox_addresses(p_cc),recipients_imported=true,
 draft_cc=case when not m.cc_initialized and m.status in('new','draft','awaiting_approval') then cc else m.draft_cc end,
 revision=m.revision+case when not m.cc_initialized and m.status in('new','draft','awaiting_approval') and m.draft_cc is distinct from cc then 1 else 0 end,
 cc_initialized=true where id=p_id;
end;$$;
create or replace function public.inbox_save_draft(p_id uuid,p_revision integer,p_to text,p_subject text,p_body text,p_language text,p_assigned uuid default null) returns integer language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;
begin
 if not portal_private.inbox_allowed(p_id) then raise exception 'Inbox record not accessible';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if m.revision<>p_revision or m.status in('sending','sent','delivery_uncertain','closed') then raise exception 'Record changed or delivery locked; refresh';end if;
 if p_to !~ '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}$' or length(p_to)>254 or p_to ~ '[\r\n]' or lower(p_to)=m.mailbox then raise exception 'Valid external recipient required';end if;
 if length(trim(p_subject)) not between 1 and 200 or p_subject ~ '[\r\n]' or length(trim(p_body)) not between 1 and 12000 or p_language not in('nl','en','de','es','ar') then raise exception 'Complete reply required';end if;
 if m.mailbox<>'info@nexint.eu' and p_assigned is not null then raise exception 'Personal mailbox cannot be assigned';end if;
 if m.mailbox='info@nexint.eu' and p_assigned is distinct from m.assigned_to and not portal_private.inbox_mailbox_owner(m.mailbox) then raise exception 'Only JP can assign intake';end if;
 if p_assigned is not null and not exists(select 1 from public.portal_members a left join public.portal_staff s on s.user_id=a.user_id where a.user_id=p_assigned and a.active and (a.is_admin or (a.is_staff and s.active and s.role='sales_operations'))) then raise exception 'Active employee required';end if;
 update public.portal_inbox_messages set draft_to=lower(p_to),draft_subject=trim(p_subject),draft_body=trim(p_body),draft_language=p_language,assigned_to=p_assigned,status='awaiting_approval',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event) values(p_id,auth.uid(),'draft_saved_approval_required');
 return m.revision+1;
end;$$;
