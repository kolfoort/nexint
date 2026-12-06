-- Owner-reviewed business relation intake. No automatic invitation, auth account or commercial deal.
create table public.portal_inbox_relations (
 id uuid primary key default gen_random_uuid(),message_id uuid not null unique references public.portal_inbox_messages(id),
 revision integer not null default 1,details jsonb not null default '{}',evidence jsonb not null default '{}',
 role text not null default 'client' check(role in('client','supplier','broker','introducer','other')),
 language text not null default 'en' check(language in('nl','en','de','es','ar')),
 state text not null default 'draft' check(state in('draft','prepared','submitted','complete','revoked')),
 company_id uuid references public.portal_companies(id),invitation_id uuid references public.portal_inbox_messages(id),
 token_hash text unique check(token_hash ~ '^[0-9a-f]{64}$'),expires_at timestamptz,require_registry boolean not null default true,
 created_by uuid not null,created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table public.portal_inbox_relation_files (
 id uuid primary key default gen_random_uuid(),relation_id uuid not null references public.portal_inbox_relations(id),name text not null,
 bytes integer not null check(bytes between 1 and 10000000),mime_type text not null check(mime_type in('application/pdf','image/png','image/jpeg')),
 object_path text not null unique,sha256 text not null check(sha256 ~ '^[0-9a-f]{64}$'),created_at timestamptz not null default now()
);
alter table public.portal_inbox_relations enable row level security;alter table public.portal_inbox_relation_files enable row level security;
revoke all on public.portal_inbox_relations,public.portal_inbox_relation_files from public,anon,authenticated,service_role;
create function portal_private.inbox_relation_allowed(p_message uuid) returns boolean language sql stable security definer set search_path='' as $$select portal_private.inbox_owns_message(p_message) and exists(select 1 from public.portal_inbox_messages where id=p_message and mailbox in('info@nexint.eu','jpk@nexint.eu'))$$;
create function portal_private.inbox_relation_details(p_data jsonb) returns jsonb language plpgsql immutable set search_path='' as $$declare k text;v text;result jsonb:='{}';maxlen integer;begin
 if jsonb_typeof(p_data)<>'object' then raise exception 'Profile fields required';end if;
 foreach k in array array['B_COMPANY','B_REGISTRATION','B_ADDRESS','B_COUNTRY','B_REPRESENTATIVE','B_TITLE','B_PHONE','B_EMAIL','B_WEBSITE'] loop
 v:=trim(coalesce(p_data->>k,''));maxlen:=case k when 'B_ADDRESS' then 150 when 'B_REGISTRATION' then 60 when 'B_COUNTRY' then 60 when 'B_REPRESENTATIVE' then 80 when 'B_TITLE' then 80 when 'B_PHONE' then 50 else 100 end;
 if length(v)>maxlen  then raise exception 'Invalid profile field';end if;
 if k='B_EMAIL' then v:=lower(v);if v !~ '^[A-Za-z0-9.!#$%&''*+/=?^_`{|}~-]+@[A-Za-z0-9.-]+[.][A-Za-z]{2,}$' or v ~ '[\r\n]' then raise exception 'Valid business email required';end if;end if;
 result:=result||jsonb_build_object(k,v);end loop;return result;end$$;
create function portal_private.inbox_relation_duplicates(p_details jsonb,p_exclude uuid default null) returns jsonb language sql stable security definer set search_path='' as $$
 select jsonb_build_object('companies',coalesce((select jsonb_agg(x) from (
 select c.id,c.details->>'B_COMPANY' name,c.details->>'B_EMAIL' email,c.details->>'B_REGISTRATION' registration,c.access_state
 from public.portal_companies c where c.id is distinct from p_exclude and portal_private.crm_company_allowed(c.id) and (
 lower(c.details->>'B_EMAIL')=lower(p_details->>'B_EMAIL')
 or (coalesce(p_details->>'B_REGISTRATION','')<>'' and regexp_replace(lower(c.details->>'B_REGISTRATION'),'[^a-z0-9]','','g')=regexp_replace(lower(p_details->>'B_REGISTRATION'),'[^a-z0-9]','','g') and (coalesce(c.details->>'B_COUNTRY','')='' or coalesce(p_details->>'B_COUNTRY','')='' or lower(c.details->>'B_COUNTRY')=lower(p_details->>'B_COUNTRY')))
 or (coalesce(p_details->>'B_COMPANY','')<>'' and lower(trim(c.details->>'B_COMPANY'))=lower(trim(p_details->>'B_COMPANY')) and (coalesce(c.details->>'B_COUNTRY','')='' or coalesce(p_details->>'B_COUNTRY','')='' or lower(c.details->>'B_COUNTRY')=lower(p_details->>'B_COUNTRY')))
 ) limit 10)x),'[]'::jsonb),
 'existing_account',exists(select 1 from public.portal_members where lower(email)=lower(p_details->>'B_EMAIL')));
$$;
create function portal_private.inbox_relation_stage(p_id uuid) returns text language sql stable security definer set search_path='' as $$
 select case when r.state<>'prepared' then r.state when r.expires_at<=now() then 'expired' when exists(select 1 from public.portal_inbox_outbox j where j.message_id=r.invitation_id and j.state='sent') then 'invited' when exists(select 1 from public.portal_inbox_outbox j where j.message_id=r.invitation_id and j.state in('sending','delivery_uncertain')) then 'delivery_uncertain' else 'prepared' end from public.portal_inbox_relations r where r.id=p_id;
$$;
create function public.inbox_relation_get(p_message uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$declare r public.portal_inbox_relations;begin
 if not portal_private.inbox_relation_allowed(p_message) then raise exception 'Business mailbox owner with MFA required';end if;
 select * into r from public.portal_inbox_relations where message_id=p_message or invitation_id=p_message order by message_id=p_message desc limit 1;
 if not found then return null;end if;
 return (to_jsonb(r)-'token_hash')||jsonb_build_object('details',coalesce((select details from public.portal_companies where id=r.company_id),r.details),'stage',portal_private.inbox_relation_stage(r.id),'duplicates',portal_private.inbox_relation_duplicates(coalesce((select details from public.portal_companies where id=r.company_id),r.details),r.company_id),
 'profile_version',(select version from public.portal_companies where id=r.company_id),
 'files',coalesce((select jsonb_agg(to_jsonb(f)-'object_path'-'sha256') from public.portal_inbox_relation_files f where relation_id=r.id),'[]'::jsonb));end$$;
create function public.inbox_relation_save(p_message uuid,p_revision integer,p_details jsonb,p_evidence jsonb,p_role text,p_language text,p_require_registry boolean) returns uuid language plpgsql security definer set search_path='' as $$declare r public.portal_inbox_relations;d jsonb;begin
 if not portal_private.inbox_relation_allowed(p_message) then raise exception 'Business mailbox owner with MFA required';end if;
 perform 1 from public.portal_inbox_messages where id=p_message for update;select * into r from public.portal_inbox_relations where message_id=p_message for update;
 if coalesce(r.revision,0)<>p_revision or (r.id is not null and r.state<>'draft') then raise exception 'Relation proposal changed';end if;
 d:=portal_private.inbox_relation_details(p_details);if octet_length(coalesce(p_evidence,'{}')::text)>10000 then raise exception 'Evidence too long';end if;
 insert into public.portal_inbox_relations(message_id,details,evidence,role,language,require_registry,created_by) values(p_message,d,coalesce(p_evidence,'{}'),p_role,p_language,p_require_registry,auth.uid())
 on conflict(message_id) do update set details=excluded.details,evidence=excluded.evidence,role=excluded.role,language=excluded.language,require_registry=excluded.require_registry,revision=portal_inbox_relations.revision+1,updated_at=now() returning * into r;return r.id;end$$;
create function public.inbox_relation_prepare(p_id uuid,p_revision integer,p_hash text,p_body text,p_subject text,p_confirm boolean,p_renew boolean default false) returns jsonb language plpgsql security definer set search_path='' as $$
declare r public.portal_inbox_relations;m public.portal_inbox_messages;cid uuid;mid uuid;dups jsonb;token text;
begin
 select * into r from public.portal_inbox_relations where id=p_id for update;
 if not found or not portal_private.inbox_relation_allowed(r.message_id) or p_confirm is distinct from true then raise exception 'Owner review required';end if;
 if r.state='prepared' and r.invitation_id is not null and not p_renew then return jsonb_build_object('company',r.company_id,'invitation',r.invitation_id);end if;
 if r.revision<>p_revision or r.state not in('draft','prepared','revoked') or (r.state<>'draft' and not p_renew) or p_hash is null or p_hash !~ '^[0-9a-f]{64}$' then raise exception 'Proposal changed';end if;
 perform pg_advisory_xact_lock(hashtextextended('nexora-inbox-relation-create',0));
 if r.state<>'draft' and exists(select 1 from public.portal_inbox_outbox where message_id=r.invitation_id and state in('queued','sending','delivery_uncertain')) then raise exception 'Inspect approved delivery before renewing';end if;
 dups:=portal_private.inbox_relation_duplicates(r.details,r.company_id);
 if jsonb_array_length(dups->'companies')>0 or (dups->>'existing_account')::boolean or exists(select 1 from public.portal_inbox_relations x where x.id<>r.id and x.state in('prepared','submitted','complete') and x.details->>'B_EMAIL'=r.details->>'B_EMAIL') then raise exception 'Existing company, account or invitation requires manual linking';end if;
 token:=substring(p_body from 'https://nexint[.]eu/complete-profile[.]html#token=([0-9a-f]{96})');
 if token is null or encode(sha256(convert_to(token,'UTF8')),'hex')<>p_hash then raise exception 'Secure profile link required';end if;
 select * into m from public.portal_inbox_messages where id=r.message_id;
 if r.details->>'B_EMAIL'=m.mailbox then raise exception 'External recipient required';end if;
 cid:=r.company_id;
 if cid is null then insert into public.portal_companies(details,created_by) values(r.details||jsonb_build_object('B_STAMP_PATH',''),auth.uid()) returning id into cid;
 perform public.crm_save(null,null,'company_meta',cid,null,jsonb_build_object('title',coalesce(nullif(r.details->>'B_COMPANY',''),r.details->>'B_EMAIL'),'roles',case when r.role='other' then '[]'::jsonb else jsonb_build_array(r.role) end,'owner_id',auth.uid()::text,'next_action','Profile completion invitation pending approval'),null);
 if coalesce(r.details->>'B_REPRESENTATIVE','')<>'' then perform public.crm_save(null,null,'contact',cid,null,jsonb_build_object('name',r.details->>'B_REPRESENTATIVE','email',r.details->>'B_EMAIL','phone',r.details->>'B_PHONE','title',r.details->>'B_TITLE'),null);end if;
 end if;
 if r.invitation_id is not null then
 update public.portal_inbox_messages set status='closed',revision=revision+1,updated_at=now() where id=r.invitation_id and status in('new','draft','awaiting_approval');
 end if;
 mid:=public.inbox_compose(m.mailbox,r.details->>'B_EMAIL',p_subject,r.language,r.message_id,false);
 perform public.inbox_save_reply(mid,1,r.details->>'B_EMAIL','{}','{}',p_subject,p_body,r.language,null);
 update public.portal_inbox_relations set company_id=cid,invitation_id=mid,token_hash=p_hash,expires_at=now()+interval '7 days',state='prepared',revision=revision+1,updated_at=now() where id=r.id;
 insert into public.portal_inbox_desk(message_id,company_id,stage,updated_by) values(r.message_id,cid,'action',auth.uid()) on conflict(message_id) do update set company_id=excluded.company_id,revision=portal_inbox_desk.revision+1,updated_at=now();
 return jsonb_build_object('company',cid,'invitation',mid);end$$;
create function portal_private.inbox_profile_authorized(p_hash text) returns uuid language plpgsql stable security definer set search_path='' as $$declare result uuid;begin
 if p_hash !~ '^[0-9a-f]{64}$' then raise exception 'Link unavailable';end if;
 select r.id into result from public.portal_inbox_relations r join public.portal_companies c on c.id=r.company_id
 where r.token_hash=p_hash and r.expires_at>now() and r.state in('prepared','submitted','complete') and c.access_state='active'
 and exists(select 1 from public.portal_inbox_outbox j where j.message_id=r.invitation_id and j.state='sent');
 if result is null then raise exception 'Link unavailable or expired';end if;return result;end$$;
create function public.inbox_profile_get(p_hash text) returns jsonb language plpgsql stable security definer set search_path='' as $$declare rid uuid;begin
 rid:=portal_private.inbox_profile_authorized(p_hash);
 return (select jsonb_build_object('id',r.id,'details',c.details-'B_STAMP_PATH','version',c.version,'state',r.state,'language',r.language,'require_registry',r.require_registry,'expires_at',r.expires_at,
 'files',coalesce((select jsonb_agg(jsonb_build_object('name',f.name,'bytes',f.bytes)) from public.portal_inbox_relation_files f where relation_id=rid),'[]'::jsonb)) from public.portal_inbox_relations r join public.portal_companies c on c.id=r.company_id where r.id=rid);end$$;
create function public.inbox_profile_file(p_hash text,p_name text,p_mime text,p_bytes integer,p_path text,p_sha text) returns void language plpgsql security definer set search_path='' as $$declare rid uuid;r public.portal_inbox_relations;begin
 rid:=portal_private.inbox_profile_authorized(p_hash);select * into r from public.portal_inbox_relations where id=rid for update;
 if r.state<>'prepared' or length(p_name) not between 1 and 200 or p_name ~ '[\r\n]' or p_path not like 'onboarding/'||rid||'/%' or p_path ~ '\.\.' or (select count(*) from public.portal_inbox_relation_files where relation_id=rid)>=5 or (select coalesce(sum(bytes),0) from public.portal_inbox_relation_files where relation_id=rid)+p_bytes>20000000 then raise exception 'Document unavailable or limit reached';end if;
 insert into public.portal_inbox_relation_files(relation_id,name,bytes,mime_type,object_path,sha256) values(rid,p_name,p_bytes,p_mime,p_path,p_sha);end$$;
create function public.inbox_profile_submit(p_hash text,p_version integer,p_details jsonb,p_confirm boolean) returns void language plpgsql security definer set search_path='' as $$declare rid uuid;r public.portal_inbox_relations;c public.portal_companies;d jsonb;k text;begin
 rid:=portal_private.inbox_profile_authorized(p_hash);select * into r from public.portal_inbox_relations where id=rid for update;
 select * into c from public.portal_companies where id=r.company_id for update;
 if r.state<>'prepared' or p_confirm is distinct from true or c.version<>p_version or c.status='approved' then raise exception 'Profile changed or already submitted';end if;
 d:=portal_private.inbox_relation_details(p_details);
 if d->>'B_EMAIL' is distinct from r.details->>'B_EMAIL' then raise exception 'Invitation email cannot be changed';end if;
 foreach k in array array['B_COMPANY','B_REGISTRATION','B_ADDRESS','B_COUNTRY','B_REPRESENTATIVE','B_TITLE','B_PHONE'] loop if coalesce(d->>k,'')='' then raise exception 'Complete the required fields';end if;end loop;
 if r.require_registry and not exists(select 1 from public.portal_inbox_relation_files where relation_id=rid) then raise exception 'Company registration document required';end if;
 update public.portal_companies set details=d||jsonb_build_object('B_STAMP_PATH',coalesce(c.details->>'B_STAMP_PATH','')),version=version+1,status='pending',approved_by=null,approved_at=null,updated_at=now() where id=c.id;
 update public.portal_inbox_relations set state='submitted',revision=revision+1,updated_at=now() where id=rid;
 -- A submission is data for review, not verification, commercial acceptance or portal-account approval.
end$$;
create function public.inbox_relation_review(p_id uuid,p_version integer,p_confirm boolean) returns void language plpgsql security definer set search_path='' as $$declare r public.portal_inbox_relations;begin
 select * into r from public.portal_inbox_relations where id=p_id for update;
 if not found or not portal_private.inbox_relation_allowed(r.message_id) or p_confirm is distinct from true or r.state<>'submitted' then raise exception 'Owner review required';end if;
 if r.require_registry and not exists(select 1 from public.portal_inbox_relation_files where relation_id=r.id) then raise exception 'Review registration evidence first';end if;
 if jsonb_array_length(portal_private.inbox_relation_duplicates((select details from public.portal_companies where id=r.company_id),r.company_id)->'companies')>0 then raise exception 'Existing company match requires manual review';end if;
 perform public.approve_company_profile(r.company_id,p_version);
 update public.portal_inbox_relations set state='complete',revision=revision+1,updated_at=now() where id=r.id;
end$$;
create function public.inbox_relation_progress() returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.crm_internal() then raise exception 'Employee with MFA required';end if;
 return coalesce((select jsonb_agg(jsonb_build_object('company_id',r.company_id,'stage',portal_private.inbox_relation_stage(r.id),'expires_at',r.expires_at,'updated_at',r.updated_at)) from public.portal_inbox_relations r where r.company_id is not null and portal_private.crm_company_allowed(r.company_id)),'[]'::jsonb);end$$;
create function public.inbox_relation_file_context(p_id uuid,p_file uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$declare r public.portal_inbox_relations;begin
 select * into r from public.portal_inbox_relations where id=p_id;
 if not found or not portal_private.inbox_relation_allowed(r.message_id) then raise exception 'Owner required';end if;
 return (select to_jsonb(f) from public.portal_inbox_relation_files f where f.id=p_file and f.relation_id=p_id);end$$;
create function portal_private.check_profile_invitation() returns trigger language plpgsql security definer set search_path='' as $$declare r public.portal_inbox_relations;token text;begin
 select * into r from public.portal_inbox_relations where invitation_id=new.message_id;
 if not found then return new;end if;
 token:=substring(new.payload->>'body' from 'https://nexint[.]eu/complete-profile[.]html#token=([0-9a-f]{96})');
 if r.state<>'prepared' or r.expires_at<=now() or token is null or encode(sha256(convert_to(token,'UTF8')),'hex')<>r.token_hash or new.payload->>'to'<>r.details->>'B_EMAIL'
 or exists(select 1 from jsonb_array_elements_text(coalesce(new.payload->'cc','[]')||coalesce(new.payload->'bcc','[]')) x where x !~ '@nexint[.]eu$') then raise exception 'Review the invitation recipient, internal copies and original secure link';end if;
 return new;end$$;
create trigger guard_profile_invitation before insert on public.portal_inbox_outbox for each row execute function portal_private.check_profile_invitation();
do $$declare r record;begin
 for r in select p.oid::regprocedure sig,p.proname n,n.nspname ns from pg_proc p join pg_namespace n on n.oid=p.pronamespace where n.nspname in('public','portal_private') and p.proname in('inbox_relation_allowed','inbox_relation_details','inbox_relation_duplicates','inbox_relation_stage','inbox_relation_get','inbox_relation_save','inbox_relation_prepare','inbox_profile_authorized','inbox_profile_get','inbox_profile_file','inbox_profile_submit','inbox_relation_review','inbox_relation_progress','inbox_relation_file_context','check_profile_invitation') loop
 execute format('revoke all on function %s from public,anon,authenticated,service_role',r.sig);
 if r.ns='public' then execute format('grant execute on function %s to %I',r.sig,case when r.n in('inbox_profile_get','inbox_profile_file','inbox_profile_submit') then 'service_role' else 'authenticated' end);end if;end loop;end$$;

create function portal_private.start_profile_invitation_expiry() returns trigger language plpgsql security definer set search_path='' as $$begin
 if new.state='sent' and old.state is distinct from 'sent' then update public.portal_inbox_relations set expires_at=coalesce(new.sent_at,now())+interval '7 days',updated_at=now() where invitation_id=new.message_id and state='prepared';end if;return new;end$$;
revoke all on function portal_private.start_profile_invitation_expiry() from public,anon,authenticated,service_role;
create trigger profile_expiry_from_delivery after update on public.portal_inbox_outbox for each row execute function portal_private.start_profile_invitation_expiry();

create function public.inbox_relation_revoke(p_id uuid,p_revision integer,p_confirm boolean) returns void language plpgsql security definer set search_path='' as $$declare r public.portal_inbox_relations;begin
 select * into r from public.portal_inbox_relations where id=p_id for update;
 if not found or not portal_private.inbox_relation_allowed(r.message_id) or p_confirm is distinct from true or r.revision<>p_revision or r.state='complete' then raise exception 'Owner review required';end if;
 update public.portal_inbox_relations set state='revoked',token_hash=null,expires_at=now(),revision=revision+1,updated_at=now() where id=r.id;
end$$;
revoke all on function public.inbox_relation_revoke(uuid,integer,boolean) from public,anon,authenticated,service_role;
grant execute on function public.inbox_relation_revoke(uuid,integer,boolean) to authenticated;
