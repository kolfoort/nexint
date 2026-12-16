begin;
do $$begin
 if to_regclass('portal_private.hub_record_audit') is null or not exists(select 1 from pg_trigger where tgrelid='public.portal_crm_items'::regclass and tgname='hub_record_audit' and tgenabled<>'D') then raise exception 'Protected before-after history must be active first';end if;
end;$$;
alter table public.portal_crm_items add column if not exists lead_id uuid references public.portal_crm_items(id);
create index if not exists crm_lead_tasks on public.portal_crm_items(lead_id) where lead_id is not null;
create or replace function portal_private.crm_lead_allowed(p_lead uuid) returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.crm_internal() and exists(select 1 from public.portal_crm_items l where l.id=p_lead and l.kind='lead' and l.company_id is null and l.department='general' and not l.archived and (portal_private.business_manager() or l.data->>'owner_id'=auth.uid()::text));
$$;
create or replace function portal_private.crm_record_allowed(p_id uuid) returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.crm_internal() and exists(select 1 from public.portal_crm_items i where i.id=p_id and (portal_private.crm_item_allowed(i.company_id,i.department,i.kind) or (i.kind='lead' and portal_private.crm_lead_allowed(i.id)) or (i.kind='task' and i.company_id is null and i.deal_id is null and i.department='general' and not i.archived and portal_private.crm_lead_allowed(i.lead_id))));
$$;
revoke all on function portal_private.crm_lead_allowed(uuid),portal_private.crm_record_allowed(uuid) from public,anon,authenticated,service_role;
-- Owner changes are manager-only, including changes made through the pre-existing save RPC.
create or replace function portal_private.crm_follow_lead_owner() returns trigger language plpgsql security definer set search_path='' as $$
declare ownerid uuid;begin
 if NEW.kind<>'lead' or NEW.company_id is not null or (TG_OP='UPDATE' and NEW.data->>'owner_id' is not distinct from OLD.data->>'owner_id') then return NEW;end if;
 if not portal_private.crm_internal() or not portal_private.business_manager() then raise exception 'Management must assign the lead';end if;
 ownerid:=nullif(NEW.data->>'owner_id','')::uuid;
 if ownerid is not null and not exists(select 1 from public.portal_members m left join public.portal_staff s on s.user_id=m.user_id where m.user_id=ownerid and m.active and (m.is_admin or (m.is_staff and s.active))) then raise exception 'Active Nexora employee required';end if;
 update public.portal_crm_items set data=jsonb_set(data,'{owner_id}',to_jsonb(coalesce(ownerid::text,''))),revision=revision+1,updated_by=auth.uid(),updated_at=now() where lead_id=NEW.id and kind='task' and company_id is null and not archived;
 return NEW;
end;$$;
revoke all on function portal_private.crm_follow_lead_owner() from public,anon,authenticated,service_role;
drop trigger if exists crm_follow_lead_owner on public.portal_crm_items;
create trigger crm_follow_lead_owner after insert or update of data on public.portal_crm_items for each row execute function portal_private.crm_follow_lead_owner();
create or replace function public.crm_assign_lead(p_id uuid,p_revision integer,p_owner uuid) returns public.portal_crm_items language plpgsql security definer set search_path='' as $$
declare l public.portal_crm_items;begin
 if not portal_private.crm_internal() or not portal_private.business_manager() then raise exception 'Management with MFA required';end if;
 select * into l from public.portal_crm_items where id=p_id for update;
 if not found or l.kind<>'lead' or l.company_id is not null or l.archived or l.revision is distinct from p_revision or l.data?'converted_deal' then raise exception 'Current unconverted standalone lead required';end if;
 if nullif(l.data->>'owner_id','')::uuid is not distinct from p_owner then return l;end if;
 return public.crm_save(l.id,l.revision,'lead',null,null,l.data||jsonb_build_object('owner_id',coalesce(p_owner::text,'')),null);
end;$$;
create or replace function public.crm_save_owned_lead(p_id uuid,p_revision integer,p_data jsonb) returns public.portal_crm_items language plpgsql security definer set search_path='' as $$
declare l public.portal_crm_items;v jsonb;begin
 if not portal_private.crm_lead_allowed(p_id) then raise exception 'Assigned lead with MFA required';end if;
 select * into l from public.portal_crm_items where id=p_id for update;
 if not portal_private.crm_lead_allowed(p_id) or l.revision is distinct from p_revision or l.data?'converted_deal' then raise exception 'Lead changed; refresh';end if;
 if jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>30000 then raise exception 'Invalid lead';end if;
 if portal_private.business_manager() then return public.crm_save(l.id,l.revision,'lead',null,null,p_data,null);end if;
 if (p_data?'owner_id' and p_data->>'owner_id' is distinct from l.data->>'owner_id') or (p_data?'source' and p_data->>'source' is distinct from l.data->>'source') then raise exception 'Owner and original source are protected';end if;
 select coalesce(jsonb_object_agg(key,value),'{}'::jsonb) into v from jsonb_each(p_data) where key=any(array['title','company_name','contact_name','email','country','requester_role','product','quantity','status','notes','phones','emails','function']);
 if exists(select 1 from jsonb_each(v) where (key in('phones','emails') and jsonb_typeof(value)<>'array') or (key not in('phones','emails') and jsonb_typeof(value) not in('string','null'))) then raise exception 'Invalid lead field type';end if;
 v:=l.data||v;
 if length(trim(coalesce(v->>'title',''))) not between 1 and 200 or length(coalesce(v->>'notes',''))>8000 or length(coalesce(v->>'email',''))>254 then raise exception 'Invalid lead fields';end if;
 if coalesce(v->>'email','')<>'' and v->>'email' !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' then raise exception 'Invalid email';end if;
 if coalesce(v->>'status','new') not in('new','qualification','information_required','rejected') then raise exception 'Invalid lead status';end if;
 v:=v||jsonb_build_object('phones',coalesce(nullif(v->'phones','null'::jsonb),'[]'::jsonb),'emails',coalesce(nullif(v->'emails','null'::jsonb),'[]'::jsonb));
 if exists(select 1 from jsonb_array_elements(v->'phones') e where jsonb_typeof(e)<>'object' or jsonb_typeof(e->'number') is distinct from 'string' or length(e->>'number') not between 1 and 254 or length(coalesce(e->>'label',''))>80 or exists(select 1 from jsonb_each(e) x where x.key in('whatsapp','signal','telegram') and jsonb_typeof(x.value)<>'boolean')) then raise exception 'Invalid phone number';end if;
 if exists(select 1 from jsonb_array_elements(v->'emails') e where jsonb_typeof(e)<>'object' or jsonb_typeof(e->'address') is distinct from 'string' or length(e->>'address')>254 or e->>'address' !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' or length(coalesce(e->>'label',''))>80) then raise exception 'Invalid email address';end if;
 if jsonb_array_length(coalesce(v->'phones','[]'::jsonb))>20 or jsonb_array_length(coalesce(v->'emails','[]'::jsonb))>20 then raise exception 'Too many contact methods';end if;
 update public.portal_crm_items set data=v,revision=revision+1,updated_by=auth.uid(),updated_at=now() where id=l.id returning * into l;
 insert into portal_private.crm_events(item_id,actor,event,revision) values(l.id,auth.uid(),'save_assigned_lead',l.revision);return l;
end;$$;
create or replace function public.crm_save_lead_task(p_lead uuid,p_id uuid,p_revision integer,p_data jsonb) returns public.portal_crm_items language plpgsql security definer set search_path='' as $$
declare l public.portal_crm_items;r public.portal_crm_items;v jsonb;begin
 if not portal_private.crm_lead_allowed(p_lead) then raise exception 'Assigned lead with MFA required';end if;
 select * into l from public.portal_crm_items where id=p_lead for update;
 if not portal_private.crm_lead_allowed(p_lead) then raise exception 'Lead assignment changed';end if;
 if jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>15000 then raise exception 'Invalid task';end if;
 if p_id is not null then select * into r from public.portal_crm_items where id=p_id for update;if not found or r.kind<>'task' or r.lead_id is distinct from p_lead or r.company_id is not null or r.deal_id is not null or r.archived or r.revision is distinct from p_revision then raise exception 'Current lead task required';end if;end if;
 if length(trim(coalesce(p_data->>'title',''))) not between 1 and 200 or length(coalesce(p_data->>'notes',''))>8000 or nullif(p_data->>'due','') is null or (p_data?'done' and jsonb_typeof(p_data->'done')<>'boolean') then raise exception 'Valid title, due date and done flag required';end if;
 perform (p_data->>'due')::date;
 v:=jsonb_build_object('title',trim(p_data->>'title'),'due',p_data->>'due','done',coalesce((p_data->>'done')::boolean,false),'notes',coalesce(p_data->>'notes',''),'owner_id',coalesce(l.data->>'owner_id',''));
 if p_id is null then insert into public.portal_crm_items(kind,lead_id,department,data,created_by,updated_by) values('task',p_lead,'general',v,auth.uid(),auth.uid()) returning * into r;
 else update public.portal_crm_items set data=v,revision=revision+1,updated_by=auth.uid(),updated_at=now() where id=p_id returning * into r;end if;
 insert into portal_private.crm_events(item_id,actor,event,revision,details) values(r.id,auth.uid(),'save_lead_task',r.revision,jsonb_build_object('lead',p_lead));return r;
end;$$;
revoke all on function public.crm_assign_lead(uuid,integer,uuid),public.crm_save_owned_lead(uuid,integer,jsonb),public.crm_save_lead_task(uuid,uuid,integer,jsonb) from public,anon,authenticated,service_role;
grant execute on function public.crm_assign_lead(uuid,integer,uuid),public.crm_save_owned_lead(uuid,integer,jsonb),public.crm_save_lead_task(uuid,uuid,integer,jsonb) to authenticated;
-- Preserve the deployed CRM projection, replacing only its item visibility predicate.
do $$declare definition text;begin
 select pg_get_functiondef('public.crm_state()'::regprocedure) into definition;
 if position('portal_private.crm_record_allowed(i.id)' in definition)=0 then
 if position('portal_private.crm_item_allowed(i.company_id,i.department,i.kind)' in definition)=0 then raise exception 'Unexpected CRM state definition';end if;
 definition:=replace(definition,'portal_private.crm_item_allowed(i.company_id,i.department,i.kind)','portal_private.crm_record_allowed(i.id)');execute definition;
 end if;
end;$$;
-- Existing management-created standalone follow-ups have an exact canonical lead URL.
-- Link metadata only; preserve task text and due dates, and log changes through the audit trigger.
update public.portal_crm_items t set lead_id=l.id,data=jsonb_set(t.data,'{owner_id}',to_jsonb(coalesce(l.data->>'owner_id',''))),revision=t.revision+1,updated_at=now()
from public.portal_crm_items l where t.kind='task' and t.company_id is null and t.deal_id is null and t.lead_id is null and t.department='general' and not t.archived and l.kind='lead' and l.company_id is null and not l.archived
and t.data->>'notes' ~ ('https://hub[.]nexint[.]eu/workspace[.]html#crm/leads/'||l.id::text||'([/[:space:]]|$)')
and (select count(*) from public.portal_crm_items x where x.kind='lead' and x.company_id is null and t.data->>'notes' ~ ('https://hub[.]nexint[.]eu/workspace[.]html#crm/leads/'||x.id::text||'([/[:space:]]|$)'))=1;
commit;
