-- Internal read-only translations never replace a source, draft, recipient or approved payload.
alter table public.portal_inbox_messages add column source_language text;
create table public.portal_inbox_translations (
 id uuid primary key default gen_random_uuid(),message_id uuid not null references public.portal_inbox_messages(id),kind text not null check(kind in('source','reply')),
 target_language text not null check(target_language in('nl','en','de','es','ar')),source_hash text not null,input jsonb not null,
 state text not null default 'queued' check(state in('queued','processing','ready','failed')),result jsonb,lease uuid,started_at timestamptz,finished_at timestamptz,
 unique(message_id,kind,target_language,source_hash)
);
alter table public.portal_inbox_translations enable row level security;
revoke all on public.portal_inbox_translations from public,anon,authenticated,service_role;
create function public.inbox_prepare_translation(p_message uuid,p_kind text,p_language text,p_working jsonb default null,p_retry boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$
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
 if (select count(*) from portal_private.inbox_events where event='private_translation_started' and created_at>now()-interval '1 day')>=60 then raise exception 'Daily translation limit reached';end if;
 update public.portal_inbox_translations set state='processing',lease=gen_random_uuid(),started_at=now(),result=null where id=r.id returning * into r;
 insert into portal_private.inbox_events(message_id,actor,event,details) values(p_message,auth.uid(),'private_translation_started',jsonb_build_object('kind',p_kind,'language',p_language,'translation',r.id));
 return jsonb_build_object('id',r.id,'lease',r.lease,'state','claimed','input',r.input,'target_language',r.target_language);
end;$$;
create function public.inbox_finish_translation(p_id uuid,p_lease uuid,p_result jsonb,p_error boolean default false) returns void language plpgsql security definer set search_path='' as $$declare r public.portal_inbox_translations;begin
 if not p_error and (jsonb_typeof(p_result) is distinct from 'object' or coalesce(length(p_result->>'body'),0) not between 1 and 400000 or coalesce(length(p_result->>'subject'),0)>2000 or coalesce(length(p_result->>'summary'),0)>4000 or coalesce(p_result->>'source_language','') not in('nl','en','de','es','ar','other')) then raise exception 'Invalid translation output';end if;
 update public.portal_inbox_translations set state=case when p_error then 'failed' else 'ready' end,result=case when p_error then null else jsonb_build_object('subject',p_result->>'subject','body',p_result->>'body','summary',p_result->>'summary','source_language',p_result->>'source_language') end,finished_at=now() where id=p_id and lease=p_lease and state='processing' returning * into r;
 if not found then raise exception 'Translation lease unavailable';end if;
 if not p_error and r.kind='source' and r.result->>'source_language' in('nl','en','de','es','ar') then update public.portal_inbox_messages set source_language=r.result->>'source_language' where id=r.message_id and source_language is null;end if;
 insert into portal_private.inbox_events(message_id,event,details) values(r.message_id,case when p_error then 'private_translation_failed' else 'private_translation_ready' end,jsonb_build_object('kind',r.kind,'language',r.target_language,'translation',r.id,'sent',false));
end;$$;
revoke all on function public.inbox_prepare_translation(uuid,text,text,jsonb,boolean),public.inbox_finish_translation(uuid,uuid,jsonb,boolean) from public,anon,authenticated,service_role;
grant execute on function public.inbox_prepare_translation(uuid,text,text,jsonb,boolean) to authenticated;
grant execute on function public.inbox_finish_translation(uuid,uuid,jsonb,boolean) to service_role;
create or replace function public.inbox_finish_ai(p_id uuid,p_lease uuid,p_revision integer,p_result jsonb) returns void language plpgsql security definer set search_path='' as $$begin
 if coalesce(p_result->>'language','') not in('nl','en','de','es','ar') or length(coalesce(p_result->>'body','')) not between 1 and 12000 or length(coalesce(p_result->>'subject','')) not between 1 and 200 or (p_result->>'subject') ~ '[\r\n]' or coalesce(p_result->>'category','') not in('trade_enquiry','supplier_offer','broker_intro','general','unsolicited') then raise exception 'Invalid AI draft';end if;
 update public.portal_inbox_messages set source_language=coalesce(source_language,p_result->>'language'),category=p_result->>'category',summary=left(p_result->>'summary',1200),draft_to=sender,draft_subject=p_result->>'subject',draft_body=p_result->>'body',draft_language=p_result->>'language',ai_assisted=true,status='draft',revision=revision+1,ai_lease=null,updated_at=now() where id=p_id and status='new' and revision=p_revision and ai_lease=p_lease;
 if not found then raise exception 'Message changed; AI result discarded';end if;
 insert into portal_private.inbox_events(message_id,event) values(p_id,'ai_draft_ready_not_approved');
end;$$;
