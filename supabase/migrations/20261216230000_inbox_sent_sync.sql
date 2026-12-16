-- Immutable Sent snapshots, read-only IMAP coordinates and exact reply reconciliation.
begin;
create table public.portal_inbox_sent_messages(
 id uuid primary key default gen_random_uuid(),mailbox text not null references public.portal_inbox_mailboxes(address),
 portal_message_id uuid not null references public.portal_inbox_messages(id),message_id text not null,
 from_address text not null,to_addresses text[] not null,cc_addresses text[] not null,bcc_addresses text[] not null,
 subject text not null,body text not null,body_state text not null check(body_state in('available','unavailable')),
 sent_at timestamptz not null,reference_ids text[] not null,in_reply_to text,imported_at timestamptz not null default now(),
 unique(mailbox,message_id)
);
create table public.portal_inbox_sent_uids(
 mailbox text not null references public.portal_inbox_mailboxes(address),folder text not null,uid_validity text not null,imap_uid bigint not null check(imap_uid>0),
 snapshot_id uuid references public.portal_inbox_sent_messages(id),outcome text not null,created_at timestamptz not null default now(),
 primary key(mailbox,folder,uid_validity,imap_uid)
);
create table public.portal_inbox_sent_sync(
 mailbox text primary key references public.portal_inbox_mailboxes(address),folder text,uid_validity text,
 total integer,remaining integer,last_sync_at timestamptz,last_error text
);
do $$declare name text;begin foreach name in array array['portal_inbox_sent_messages','portal_inbox_sent_uids','portal_inbox_sent_sync'] loop
 execute format('alter table public.%I enable row level security',name);execute format('revoke all on public.%I from public,anon,authenticated,service_role',name);end loop;end$$;
create function public.inbox_sent_known(p_mailbox text,p_folder text,p_validity text) returns jsonb language sql stable security definer set search_path='' as $$select coalesce(jsonb_agg(imap_uid),'[]'::jsonb) from public.portal_inbox_sent_uids where mailbox=p_mailbox and folder=p_folder and uid_validity=p_validity$$;
create function public.inbox_sent_checkpoint(p_mailbox text,p_folder text,p_validity text,p_total integer,p_remaining integer,p_error text) returns void language plpgsql security definer set search_path='' as $$begin
 if not portal_private.inbox_mailbox_sync(p_mailbox) then raise exception 'Mailbox sync disabled';end if;
 insert into public.portal_inbox_sent_sync(mailbox,folder,uid_validity,total,remaining,last_sync_at,last_error) values(p_mailbox,p_folder,p_validity,p_total,p_remaining,case when p_error is null then now() else null end,case when p_error is null then null else 'Sent synchronization needs attention' end)
 on conflict(mailbox) do update set folder=excluded.folder,uid_validity=excluded.uid_validity,total=coalesce(excluded.total,portal_inbox_sent_sync.total),remaining=coalesce(excluded.remaining,portal_inbox_sent_sync.remaining),last_sync_at=coalesce(excluded.last_sync_at,portal_inbox_sent_sync.last_sync_at),last_error=excluded.last_error;
end$$;
create function public.inbox_sent_status(p_mailbox text) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.inbox_mailbox_owner(p_mailbox) then raise exception 'Mailbox owner with MFA required';end if;
 return coalesce((select to_jsonb(s) from public.portal_inbox_sent_sync s where s.mailbox=p_mailbox),jsonb_build_object('mailbox',p_mailbox,'remaining',null,'last_sync_at',null));
end$$;
create function public.inbox_store_sent(p_mailbox text,p_folder text,p_validity text,p_uid bigint,p_message jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare sid uuid;pid uuid;mid text:=p_message->>'message_id';sent_date timestamptz;tos text[];ccs text[];bccs text[];refs text[];incoming public.portal_inbox_messages;outcome text;
begin
 if not portal_private.inbox_mailbox_sync(p_mailbox) then raise exception 'Mailbox sync disabled';end if;
 if p_uid<1 or length(p_folder) not between 1 and 500 or length(p_validity) not between 1 and 100 or octet_length(p_message::text)>1500000 then raise exception 'Invalid Sent source';end if;
 perform pg_advisory_xact_lock(hashtextextended('sent:'||p_mailbox,0));
 if exists(select 1 from public.portal_inbox_sent_uids where mailbox=p_mailbox and folder=p_folder and uid_validity=p_validity and imap_uid=p_uid) then return null;end if;
 if lower(coalesce(p_message->>'from',''))<>lower(p_mailbox) or coalesce(mid,'') !~ '^<[^<>[:space:]]{1,240}>$' or nullif(p_message->>'sent_at','') is null then
 insert into public.portal_inbox_sent_uids values(p_mailbox,p_folder,p_validity,p_uid,null,'unmatched_headers',now());return null;end if;
 sent_date:=(p_message->>'sent_at')::timestamptz;if sent_date>now()+interval '1 day' then raise exception 'Future Sent date';end if;
 tos:=array(select distinct lower(x) from jsonb_array_elements_text(coalesce(p_message->'to','[]'::jsonb)) x where x !~ '[\r\n]' and length(x)<=254 limit 50);
 ccs:=array(select distinct lower(x) from jsonb_array_elements_text(coalesce(p_message->'cc','[]'::jsonb)) x where x !~ '[\r\n]' and length(x)<=254 limit 50);
 bccs:=array(select distinct lower(x) from jsonb_array_elements_text(coalesce(p_message->'bcc','[]'::jsonb)) x where x !~ '[\r\n]' and length(x)<=254 limit 50);
 refs:=array(select distinct x from jsonb_array_elements_text(coalesce(p_message->'references','[]'::jsonb)||jsonb_build_array(p_message->>'in_reply_to')) x where x ~ '^<[^<>[:space:]]{1,240}>$' limit 100);
 select id,portal_message_id into sid,pid from public.portal_inbox_sent_messages where mailbox=p_mailbox and message_id=mid;
 if sid is null then
 select j.message_id into pid from public.portal_inbox_outbox j join public.portal_inbox_messages m on m.id=j.message_id where m.mailbox=p_mailbox and j.smtp_message_id=mid limit 1;
 if pid is null then
 pid:=gen_random_uuid();insert into public.portal_inbox_messages(id,mailbox,uid_validity,imap_uid,sender,subject,body,received_at,flags,status,draft_to,draft_cc,draft_bcc,draft_subject,draft_body,draft_language,message_id,reference_ids,cc_initialized,in_server_inbox)
 values(pid,p_mailbox,'sent:'||pid,1,p_mailbox,left(coalesce(p_message->>'subject',''),200),'',sent_date,case when p_message->>'body_state'='available' then array['outgoing_draft','external_sent'] else array['outgoing_draft','external_sent','sent_body_unavailable'] end,'sent',array_to_string(tos,', '),ccs,bccs,left(coalesce(p_message->>'subject',''),200),left(coalesce(p_message->>'body',''),300000),'en',mid,refs,true,false);
 end if;
 insert into public.portal_inbox_sent_messages(mailbox,portal_message_id,message_id,from_address,to_addresses,cc_addresses,bcc_addresses,subject,body,body_state,sent_at,reference_ids,in_reply_to)
 values(p_mailbox,pid,mid,p_mailbox,tos,ccs,bccs,left(coalesce(p_message->>'subject',''),200),left(coalesce(p_message->>'body',''),300000),case when p_message->>'body_state'='available' then 'available' else 'unavailable' end,sent_date,refs,p_message->>'in_reply_to') returning id into sid;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(pid,null,'sent_mail_observed',jsonb_build_object('snapshot',sid,'source','server_sent_folder','smtp_performed',false));
 end if;
 insert into public.portal_inbox_sent_uids values(p_mailbox,p_folder,p_validity,p_uid,sid,'imported',now());
 -- Exact RFC reply identifiers + actual correspondent + chronology. Never match subjects.
 for incoming in select m.* from public.portal_inbox_messages m where m.mailbox=p_mailbox and m.message_id=any(refs) and lower(m.sender)=any(tos||ccs) and m.received_at<=sent_date and m.status in('new','draft','awaiting_approval') and not('outgoing_draft'=any(m.flags))
 and not exists(select 1 from portal_private.inbox_events saved where saved.message_id=m.id and saved.event='draft_saved_approval_required' and saved.actor is not null and saved.created_at>sent_date and not exists(select 1 from portal_private.inbox_events applied join public.portal_inbox_rewrites r on r.id::text=applied.details->>'rewrite' where applied.message_id=m.id and applied.event='rewrite_applied_approval_required' and applied.created_at=saved.created_at and r.instruction like '[AUTO_INITIAL_DRAFT]%')) for update loop
 insert into portal_private.inbox_events(message_id,actor,event,details) values(incoming.id,null,'external_reply_observed',jsonb_build_object('sent_snapshot',sid,'sent_at',sent_date,'previous_status',incoming.status,'draft_preserved',true));
 update public.portal_inbox_messages set status='closed',revision=revision+1,updated_at=now() where id=incoming.id;
 update public.portal_inbox_desk set stage='done',revision=revision+1,updated_at=now() where message_id=incoming.id and stage<>'done';
 end loop;
 return pid;
end$$;
revoke all on function public.inbox_sent_known(text,text,text),public.inbox_sent_checkpoint(text,text,text,integer,integer,text),public.inbox_store_sent(text,text,text,bigint,jsonb),public.inbox_sent_status(text) from public,anon,authenticated,service_role;
grant execute on function public.inbox_sent_known(text,text,text),public.inbox_sent_checkpoint(text,text,text,integer,integer,text),public.inbox_store_sent(text,text,text,bigint,jsonb) to service_role;
grant execute on function public.inbox_sent_status(text) to authenticated;
-- Include immutable externally sent mail in the existing authorised conversation.
do $patch$ declare definition text;old text;replacement text;begin
 definition:=pg_get_functiondef('public.inbox_thread(uuid)'::regprocedure);
 old:=$old$from public.portal_inbox_outbox j join chain c on c.id=j.message_id where j.state in('sent','delivery_uncertain')$old$;
 replacement:=old||$new$ union all select s.id::text,s.portal_message_id,'outgoing',s.sent_at,s.from_address,s.subject,s.body,'sent',jsonb_build_object('to',array_to_string(s.to_addresses,', '),'cc',to_jsonb(s.cc_addresses))||case when portal_private.inbox_owns_message(s.portal_message_id) then jsonb_build_object('bcc',to_jsonb(s.bcc_addresses)) else '{}'::jsonb end from public.portal_inbox_sent_messages s join chain c on c.id=s.portal_message_id where not exists(select 1 from public.portal_inbox_outbox j where j.smtp_message_id=s.message_id and j.message_id=s.portal_message_id)$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Thread patch mismatch';end if;execute replace(definition,old,replacement);
 definition:=pg_get_functiondef('public.inbox_search(text,text,text,integer,timestamptz,timestamptz,boolean)'::regprocedure);
 old:=$old$select j.sent_at,j.payload from public.portal_inbox_outbox j where j.message_id=m.id and j.state='sent' order by j.sent_at desc,j.id desc limit 1$old$;
 replacement:=$new$select entries.sent_at,entries.payload from (select j.id,j.sent_at,j.payload from public.portal_inbox_outbox j where j.message_id=m.id and j.state='sent' union all select s.id,s.sent_at,jsonb_build_object('to',array_to_string(s.to_addresses,', '),'subject',s.subject) from public.portal_inbox_sent_messages s where s.portal_message_id=m.id and not exists(select 1 from public.portal_inbox_outbox j where j.smtp_message_id=s.message_id and j.message_id=s.portal_message_id)) entries order by entries.sent_at desc,entries.id desc limit 1$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Sent list patch mismatch';end if;execute replace(definition,old,replacement);
end $patch$;
-- Repeated Reply on the same sent conversation resumes the owner's existing unsent reply.
do $resume$ declare definition text;old text:=$old$if p_forward then txt:=$old$;replacement text;begin
 definition:=pg_get_functiondef('public.inbox_compose(text,text,text,text,uuid,boolean)'::regprocedure);
 replacement:=$new$if not p_forward then
 perform pg_advisory_xact_lock(hashtextextended('reply:'||auth.uid()::text||':'||p_source::text,0));
 if exists(select 1 from public.portal_inbox_messages child where child.mailbox=p_mailbox and child.parent_id=p_source and child.status in('new','draft','awaiting_approval') and 'outgoing_draft'=any(child.flags) and lower(regexp_replace(child.draft_to,'\s+','','g'))=lower(regexp_replace(p_to,'\s+','','g'))) then
 return (select child.id from public.portal_inbox_messages child where child.mailbox=p_mailbox and child.parent_id=p_source and child.status in('new','draft','awaiting_approval') and 'outgoing_draft'=any(child.flags) and lower(regexp_replace(child.draft_to,'\s+','','g'))=lower(regexp_replace(p_to,'\s+','','g')) order by child.updated_at desc limit 1);
 end if;end if;
 if p_forward then txt:=$new$;
 if (length(definition)-length(replace(definition,old,'')))/length(old)<>1 then raise exception 'Reply resume patch mismatch';end if;execute replace(definition,old,replacement);
end $resume$;
notify pgrst,'reload schema';
commit;
