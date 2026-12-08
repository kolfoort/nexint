begin;
alter table public.portal_inbox_messages add column in_server_inbox boolean not null default true;
alter table public.portal_inbox_messages add column presence_checked_at timestamptz;
create function public.inbox_reconcile_presence(p_mailbox text,p_validity text,p_uids bigint[],p_snapshot_at timestamptz) returns integer language plpgsql security definer set search_path='' as $$
declare affected integer;begin
 if not exists(select 1 from public.portal_inbox_mailboxes where address=p_mailbox and sync_enabled and uid_validity=p_validity) then raise exception 'Current mailbox snapshot required';end if;
 if p_uids is null or cardinality(p_uids)>200000 or exists(select 1 from unnest(p_uids) n where n is null or n<1) or p_snapshot_at is null or p_snapshot_at>now()+interval '1 minute' or p_snapshot_at<now()-interval '10 minutes' then raise exception 'Invalid mailbox snapshot';end if;
 update public.portal_inbox_messages set in_server_inbox=(uid_validity=p_validity and imap_uid=any(p_uids)),presence_checked_at=p_snapshot_at
 where mailbox=p_mailbox and not('outgoing_draft'=any(flags)) and imported_at<=p_snapshot_at and (presence_checked_at is null or presence_checked_at<=p_snapshot_at);
 get diagnostics affected=row_count;return affected;
end$$;
revoke all on function public.inbox_reconcile_presence(text,text,bigint[],timestamptz) from public,anon,authenticated;
grant execute on function public.inbox_reconcile_presence(text,text,bigint[],timestamptz) to service_role;
create or replace function public.inbox_search(p_mailbox text,p_query text default '',p_filter text default 'open',p_offset integer default 0,p_since timestamptz default null,p_until timestamptz default null,p_files boolean default false) returns jsonb language plpgsql stable security definer set search_path='' as $$declare own boolean;begin
 if not portal_private.crm_internal() then raise exception 'Employee with MFA required';end if;own:=portal_private.inbox_mailbox_owner(p_mailbox);
 if not own and not(p_mailbox='info@nexint.eu' and exists(select 1 from public.portal_inbox_messages where mailbox=p_mailbox and assigned_to=auth.uid())) then raise exception 'Mailbox not accessible';end if;
 if length(p_query)>200 or p_offset<0 or p_offset>100000 then raise exception 'Invalid search';end if;
 return jsonb_build_object('messages',coalesce((select jsonb_agg(x.row order by x.at desc) from (
 select (to_jsonb(m)-'body'-'draft_body'-'ai_lease')||jsonb_build_object('followup',to_jsonb(d),'has_files',exists(select 1 from public.portal_inbox_attachments a where a.message_id=m.id)) row,m.received_at at
 from public.portal_inbox_messages m left join public.portal_inbox_desk d on d.message_id=m.id
 where m.mailbox=p_mailbox and (own or m.assigned_to=auth.uid()) and (m.in_server_inbox or p_filter in('all','sent','done'))
 and (p_since is null or m.received_at>=p_since) and (p_until is null or m.received_at<p_until)
 and (not p_files or exists(select 1 from public.portal_inbox_attachments a where a.message_id=m.id) or exists(select 1 from public.portal_inbox_outgoing_files f where f.message_id=m.id))
 and (p_query='' or strpos(lower(concat_ws(' ',m.sender,m.sender_name,m.subject,m.body,m.draft_body,m.draft_to,array_to_string(m.received_cc,' '),array_to_string(m.draft_cc,' '))),lower(p_query))>0
 or exists(select 1 from public.portal_inbox_attachments a where a.message_id=m.id and strpos(lower(a.name),lower(p_query))>0))
 and case p_filter when 'all' then true when 'received' then not('outgoing_draft'=any(m.flags)) when 'open' then m.status not in('sent','closed') and not('internal_notification'=any(m.flags)) and coalesce(d.stage,'action')<>'done'
 when 'today' then d.due_at<date_trunc('day',now())+interval '1 day' and d.stage<>'done'
 when 'overdue' then d.due_at<now() and d.stage<>'done' when 'waiting' then d.stage='waiting' when 'done' then d.stage='done' or m.status='closed'
 else m.status=p_filter end order by m.received_at desc limit 51 offset p_offset)x),'[]'::jsonb));end$$;


create or replace function public.inbox_mailbox_ai_candidates(p_mailbox text) returns jsonb language sql stable security definer set search_path='' as $$select coalesce(jsonb_agg(id),'[]'::jsonb) from (select id from public.portal_inbox_messages where mailbox=p_mailbox and in_server_inbox and status='new' and lower(sender)<>lower(mailbox) and cardinality(flags)=0 and (ai_lease is null or ai_started_at<now()-interval '5 minutes') order by received_at desc limit 3)m$$;
NOTIFY pgrst,'reload schema';
commit;
