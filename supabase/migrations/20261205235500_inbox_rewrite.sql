-- A rewrite is a private proposal. Generation cannot edit, approve or send the reply.
create table public.portal_inbox_rewrites (
 id uuid primary key,message_id uuid not null references public.portal_inbox_messages(id),actor uuid not null,
 source_revision integer not null,instruction text not null,working_draft jsonb not null,saved_draft jsonb not null,
 state text not null default 'queued' check(state in('queued','processing','ready','failed','applied')),
 result jsonb,lease uuid,created_at timestamptz not null default now(),finished_at timestamptz,error_code text
);
alter table public.portal_inbox_rewrites enable row level security;
revoke all on public.portal_inbox_rewrites from public,anon,authenticated,service_role;
create index on public.portal_inbox_rewrites(message_id,created_at desc);
create function public.inbox_rewrite_versions(p_message uuid) returns jsonb language plpgsql security definer set search_path='' as $$begin
 if not portal_private.inbox_owner() then raise exception 'JP approval account with MFA required';end if;
 return coalesce((select jsonb_agg(to_jsonb(r)-'lease' order by r.created_at desc) from (select * from public.portal_inbox_rewrites where message_id=p_message and actor=auth.uid() order by created_at desc limit 10)r),'[]'::jsonb);
end;$$;
create function public.inbox_request_rewrite(p_request uuid,p_message uuid,p_revision integer,p_instruction text,p_working jsonb) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;r public.portal_inbox_rewrites;working jsonb;assigned uuid;
begin
 if not portal_private.inbox_owner() then raise exception 'JP approval account with MFA required';end if;
 if p_request is null or p_message is null then raise exception 'Rewrite identifiers required';end if;
 select * into m from public.portal_inbox_messages where id=p_message for update;
 if not found or m.revision<>p_revision or m.status in('sending','sent','closed','delivery_uncertain') then raise exception 'Reply changed or delivery locked; refresh';end if;
 if length(trim(p_instruction)) not between 1 and 2000 or p_instruction is null or jsonb_typeof(p_working) is distinct from 'object' or octet_length(p_working::text)>18000 then raise exception 'A short operator instruction and current draft are required';end if;
 if coalesce(p_working->>'to','') !~ '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}$' or length(p_working->>'to')>254 or (p_working->>'to') ~ '[\r\n]' or lower(p_working->>'to')='info@nexint.eu' then raise exception 'Valid external recipient required';end if;
 if coalesce(length(trim(p_working->>'subject')),0) not between 1 and 200 or (p_working->>'subject') ~ '[\r\n]' or coalesce(length(trim(p_working->>'body')),0) not between 1 and 12000 or coalesce(p_working->>'language','') not in('nl','en','de','es','ar') then raise exception 'Complete current draft required';end if;
 assigned:=nullif(p_working->>'assigned','')::uuid;
 if assigned is not null and not exists(select 1 from public.portal_members a left join public.portal_staff s on s.user_id=a.user_id where a.user_id=assigned and a.active and (a.is_admin or (a.is_staff and s.active and s.role='sales_operations'))) then raise exception 'Active trader or management required';end if;
 working:=jsonb_build_object('to',lower(p_working->>'to'),'subject',p_working->>'subject','body',p_working->>'body','language',p_working->>'language','assigned',assigned);
 select * into r from public.portal_inbox_rewrites where id=p_request;
 if found then
  if r.actor<>auth.uid() or r.message_id<>p_message or r.source_revision<>p_revision or r.instruction<>trim(p_instruction) or r.working_draft<>working then raise exception 'Request identifier already used';end if;
  return jsonb_build_object('id',r.id,'state',r.state,'result',r.result);
 end if;
 if (select count(*) from portal_private.inbox_events where event in('ai_draft_started','ai_rewrite_started') and created_at>now()-interval '1 day')>=30 then raise exception 'Daily AI limit reached';end if;
 insert into public.portal_inbox_rewrites(id,message_id,actor,source_revision,instruction,working_draft,saved_draft) values(p_request,p_message,auth.uid(),m.revision,trim(p_instruction),working,jsonb_build_object('to',m.draft_to,'subject',m.draft_subject,'body',m.draft_body,'language',m.draft_language,'assigned',m.assigned_to,'ai_assisted',m.ai_assisted));
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_message,auth.uid(),'ai_rewrite_started',jsonb_build_object('rewrite',p_request,'source_revision',m.revision));
 return jsonb_build_object('id',p_request,'state','queued');
end;$$;
create function public.inbox_claim_rewrite(p_id uuid,p_actor uuid) returns jsonb language plpgsql security definer set search_path='' as $$
declare r public.portal_inbox_rewrites;m public.portal_inbox_messages;
begin
 select * into r from public.portal_inbox_rewrites where id=p_id;
 if not found then raise exception 'Rewrite unavailable';end if;
 select * into m from public.portal_inbox_messages where id=r.message_id for update;
 select * into r from public.portal_inbox_rewrites where id=p_id for update;
 if r.state<>'queued' or r.actor<>p_actor or m.revision<>r.source_revision or m.status in('sending','sent','closed','delivery_uncertain') or not exists(select 1 from public.portal_inbox_settings s join public.portal_members a on a.user_id=s.approver where a.user_id=p_actor and a.active and a.is_admin) then raise exception 'Rewrite changed or already processing';end if;
 update public.portal_inbox_rewrites set state='processing',lease=gen_random_uuid() where id=p_id returning * into r;
 return to_jsonb(r)||jsonb_build_object('source',jsonb_build_object('subject',m.subject,'body',left(m.body,16000)));
end;$$;
create function public.inbox_finish_rewrite(p_id uuid,p_lease uuid,p_result jsonb,p_error text default null) returns void language plpgsql security definer set search_path='' as $$declare r public.portal_inbox_rewrites;begin
 if p_error is null and (jsonb_typeof(p_result) is distinct from 'object' or coalesce(p_result->>'language','') not in('nl','en','de','es','ar') or coalesce(length(trim(p_result->>'subject')),0) not between 1 and 200 or p_result->>'subject' ~ '[\r\n]' or coalesce(length(trim(p_result->>'body')),0) not between 1 and 12000) then raise exception 'Invalid rewrite output';end if;
 update public.portal_inbox_rewrites set state=case when p_error is null then 'ready' else 'failed' end,result=case when p_error is null then jsonb_build_object('subject',p_result->>'subject','body',p_result->>'body','language',p_result->>'language') else null end,error_code=case when p_error in('provider','auth','credits','model','output','timeout') then p_error when p_error is not null then 'provider' else null end,finished_at=now() where id=p_id and state='processing' and lease=p_lease returning * into r;
 if not found then raise exception 'Rewrite lease changed or already finished';end if;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(r.message_id,r.actor,case when p_error is null then 'ai_rewrite_proposed_not_applied' else 'ai_rewrite_failed' end,jsonb_build_object('rewrite',r.id));
end;$$;
create function public.inbox_apply_rewrite(p_id uuid,p_revision integer) returns integer language plpgsql security definer set search_path='' as $$
declare r public.portal_inbox_rewrites;m public.portal_inbox_messages;new_revision integer;
begin
 if not portal_private.inbox_owner() then raise exception 'JP approval account with MFA required';end if;
 select * into r from public.portal_inbox_rewrites where id=p_id;
 if not found then raise exception 'Rewrite unavailable';end if;
 select * into m from public.portal_inbox_messages where id=r.message_id for update;
 select * into r from public.portal_inbox_rewrites where id=p_id for update;
 if r.actor<>auth.uid() or r.state<>'ready' or m.revision<>p_revision or m.revision<>r.source_revision or m.status in('sending','sent','closed','delivery_uncertain') then raise exception 'Reply changed; this proposal cannot overwrite it';end if;
 new_revision:=public.inbox_save_draft(m.id,m.revision,r.working_draft->>'to',r.result->>'subject',r.result->>'body',r.result->>'language',nullif(r.working_draft->>'assigned','')::uuid);
 update public.portal_inbox_messages set ai_assisted=true where id=m.id;
 update public.portal_inbox_rewrites set state='applied' where id=r.id;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(m.id,auth.uid(),'rewrite_applied_approval_required',jsonb_build_object('rewrite',r.id,'revision',new_revision));
 return new_revision;
end;$$;
-- Both initial drafts and explicit rewrites share the existing daily quota.
create or replace function public.inbox_claim_ai(p_id uuid) returns jsonb language plpgsql security definer set search_path='' as $$declare m public.portal_inbox_messages;token uuid:=gen_random_uuid();begin
 if (select count(*) from portal_private.inbox_events where event in('ai_draft_started','ai_rewrite_started') and created_at>now()-interval '1 day')>=30 then raise exception 'Daily AI intake limit reached';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.status<>'new' or lower(m.sender)=lower(m.mailbox) or cardinality(m.flags)>0 or (m.ai_lease is not null and m.ai_started_at>now()-interval '5 minutes') then raise exception 'Message requires manual review or already drafted';end if;
 update public.portal_inbox_messages set ai_lease=token,ai_started_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,event) values(p_id,'ai_draft_started');
 return to_jsonb(m)||jsonb_build_object('ai_lease',token);
end;$$;
do $$declare r record;begin
 for r in select p.oid::regprocedure sig,p.proname name from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname='public' and p.proname in('inbox_rewrite_versions','inbox_request_rewrite','inbox_claim_rewrite','inbox_finish_rewrite','inbox_apply_rewrite') loop
  execute format('revoke all on function %s from public,anon,authenticated,service_role',r.sig);
  if r.name in('inbox_rewrite_versions','inbox_request_rewrite','inbox_apply_rewrite') then execute format('grant execute on function %s to authenticated',r.sig);else execute format('grant execute on function %s to service_role',r.sig);end if;
 end loop;
end$$;

create or replace function public.inbox_approve_send(p_id uuid,p_revision integer,p_confirm boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$
declare m public.portal_inbox_messages;j public.portal_inbox_outbox;content jsonb;job uuid:=gen_random_uuid();
begin
 if not portal_private.inbox_owner() or p_confirm is distinct from true then raise exception 'Only JP can explicitly approve this exact reply';end if;
 if not exists(select 1 from public.portal_inbox_settings where send_enabled) then raise exception 'Draft-only mode: sending disabled';end if;
 select * into m from public.portal_inbox_messages where id=p_id for update;
 if not found or m.revision<>p_revision or m.status<>'awaiting_approval' or nullif(trim(m.draft_body),'') is null then raise exception 'Save and review this exact draft before approval';end if;
 content:=jsonb_build_object('from','info@nexint.eu','to',m.draft_to,'subject',m.draft_subject,'body',m.draft_body,'language',m.draft_language,'ai_assisted',m.ai_assisted,'in_reply_to',case when m.message_id ~ '^<[^<>[:space:]]{1,240}>$' then m.message_id else null end,'template_version',2);
 insert into public.portal_inbox_outbox(id,message_id,approved_revision,approved_by,payload,digest,smtp_message_id) values(job,p_id,m.revision,auth.uid(),content,encode(sha256(convert_to(content::text,'UTF8')),'hex'),'<inbox-'||job||'@nexint.eu>') returning * into j;
 update public.portal_inbox_messages set status='sending',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_id,auth.uid(),'exact_reply_approved',jsonb_build_object('revision',m.revision,'job',job,'digest',j.digest));
 return jsonb_build_object('id',job);
end;$$;
