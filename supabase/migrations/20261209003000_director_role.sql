begin;
-- Director is a business role. It never sets portal_members.is_admin.
alter table public.portal_staff drop constraint portal_staff_role_check;
alter table public.portal_staff add constraint portal_staff_role_check check(role in ('management','director','legal','finance','sales_operations'));
create or replace function portal_private.is_director() returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.is_active() and portal_private.session_mfa_allowed() and exists(select 1 from public.portal_members m join public.portal_staff s on s.user_id=m.user_id where m.user_id=auth.uid() and m.active and m.is_staff and s.active and s.archived_at is null and s.role='director');
$$;
create or replace function portal_private.business_manager() returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.is_active() and portal_private.session_mfa_allowed() and (portal_private.is_admin() or portal_private.is_director());
$$;
revoke all on function portal_private.is_director(),portal_private.business_manager() from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION public.set_staff_role(p_user uuid, p_revision integer, p_name text, p_role text, p_active boolean, p_confirm boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.portal_members;s public.portal_staff;
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() or p_confirm is distinct from true then raise exception 'Management confirmation required';end if;
 if p_user=auth.uid() then raise exception 'You cannot change your own management access';end if;
 if p_role not in ('management','director','legal','finance','sales_operations') or p_active is null or length(trim(p_name)) not between 1 and 120 then raise exception 'Invalid employee details';end if;
 select * into m from public.portal_members where user_id=p_user for update;
 if not found or lower(m.email) !~ '^[^@]+@nexint\.eu$' then raise exception 'Use a Nexora business account';end if;
 if exists(select 1 from public.portal_company_members where user_id=p_user) then raise exception 'This account belongs to an external company; review the account first';end if;
 select * into s from public.portal_staff where user_id=p_user for update;
 if s.archived_at is not null then raise exception 'Restore removed employee first';end if; if m.is_admin and s.user_id is null then raise exception 'Existing administrator access is protected';end if;
 if coalesce(s.revision,0) is distinct from p_revision then raise exception 'Employee changed; refresh first';end if;
 insert into public.portal_staff(user_id,display_name,role,active,updated_by) values(p_user,trim(p_name),p_role,p_active,auth.uid())
 on conflict(user_id) do update set display_name=excluded.display_name,role=excluded.role,active=excluded.active,revision=public.portal_staff.revision+1,updated_by=auth.uid(),updated_at=now();
 update public.portal_members set is_staff=true,is_admin=(p_role='management' and p_active),active=p_active where user_id=p_user;
 insert into portal_private.staff_audit(actor,event,subject) values(auth.uid(),'staff_role_or_status_changed',p_user);
end;$function$;

CREATE OR REPLACE FUNCTION public.request_staff_invite(p_email text, p_name text, p_role text, p_language text, p_confirm boolean)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i portal_private.staff_invites;e text:=lower(trim(p_email));
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() or p_confirm is distinct from true then raise exception 'Management confirmation required';end if;
 if e !~ '^[^[:space:]@]+@nexint\.eu$' or length(e)>254 or length(trim(p_name)) not between 1 and 120 or p_role not in ('management','director','legal','finance','sales_operations') or p_language not in ('nl','en','de','es','ar') then raise exception 'Invalid employee invitation';end if;
 if exists(select 1 from public.portal_members where lower(email)=e) then raise exception 'Account already exists; use existing employee account';end if;
 insert into portal_private.staff_invites(email,display_name,role,language,requested_by) values(e,trim(p_name),p_role,p_language,auth.uid()) on conflict(email) do nothing;
 select * into i from portal_private.staff_invites where email=e for update;
 if i.state='sent' or i.role<>p_role or i.display_name<>trim(p_name) or i.language<>p_language then raise exception 'Invitation exists; review before retrying';end if;
 insert into portal_private.staff_audit(actor,event,subject) values(auth.uid(),'staff_invitation_requested',i.id);return i.id;
end;$function$;

CREATE OR REPLACE FUNCTION public.my_staff_context()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare m public.portal_members;s public.portal_staff;
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_active() then raise exception 'Active account with MFA required';end if;
 select * into m from public.portal_members where user_id=auth.uid();select * into s from public.portal_staff where user_id=auth.uid() and active;
 return jsonb_build_object('is_staff',m.is_staff,'management',m.is_admin,'role',case when m.is_admin then 'management' else s.role end,'business_title',(select p.title from portal_private.staff_leadership_profiles p where p.email=lower(m.email) and (m.is_admin or (m.is_staff and s.active))), 'business_manager',portal_private.business_manager(),'director',portal_private.is_director(),'finance',m.is_admin or s.role in ('director','finance'),'legal',m.is_admin or s.role in ('director','legal'),'sales_operations',m.is_admin or s.role in ('director','sales_operations'));
end;$function$;

CREATE OR REPLACE FUNCTION portal_private.crm_company_allowed(p_company uuid)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select portal_private.crm_internal() and (portal_private.business_manager() or exists(select 1 from public.portal_company_members cm where cm.company_id=p_company and portal_private.staff_client_allowed(cm.user_id)));
$function$;

CREATE OR REPLACE FUNCTION portal_private.crm_item_allowed(p_company uuid, p_department text, p_kind text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select portal_private.crm_internal() and (portal_private.business_manager() or (p_company is not null and portal_private.crm_company_allowed(p_company)
 and exists(select 1 from public.portal_staff s where s.user_id=auth.uid() and s.active and (p_department='general' or s.role=p_department) and (p_kind<>'commission' or s.role in('legal','finance')))));
$function$;

CREATE OR REPLACE FUNCTION public.crm_save(p_id uuid, p_revision integer, p_kind text, p_company uuid, p_deal uuid, p_data jsonb, p_source_quote uuid DEFAULT NULL::uuid)
 RETURNS portal_crm_items
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare old public.portal_crm_items;saved public.portal_crm_items;parent public.portal_crm_items;normalized jsonb:='{}';key text;allowed text[];dept text:='general';r text;ownerid uuid;buyer uuid;seller uuid;broker uuid;stage text;
begin
 if not portal_private.crm_internal() then raise exception 'Nexora employee with MFA required';end if;
 select role into r from public.portal_staff where user_id=auth.uid() and active;
 if p_kind not in('lead','deal','task','activity','contact','commission','company_meta','source_link') or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>30000 then raise exception 'Invalid CRM record';end if;
 if p_id is not null then select * into old from public.portal_crm_items where id=p_id for update;if not found or old.archived or old.revision<>p_revision or old.kind<>p_kind or not portal_private.crm_item_allowed(old.company_id,old.department,old.kind) then raise exception 'Record changed or not accessible; refresh';end if;if old.kind='lead' and old.data?'converted_deal' then raise exception 'Converted lead is immutable; open its deal';end if;if old.company_id is distinct from p_company or old.deal_id is distinct from p_deal then raise exception 'Dossier links cannot be silently changed';end if;end if;
 if not portal_private.crm_item_allowed(p_company,'general',p_kind) then raise exception 'Assigned dossier required';end if;
 if p_company is not null and not exists(select 1 from public.portal_companies where id=p_company) then raise exception 'Canonical company required';end if;
 if p_deal is not null then select * into parent from public.portal_crm_items where id=p_deal and kind='deal' and not archived;if not found or parent.company_id is distinct from p_company or not portal_private.crm_item_allowed(parent.company_id,parent.department,'deal') then raise exception 'Deal must match accessible dossier';end if;end if;
 if p_kind in('deal','lead','contact','company_meta','source_link') and not (portal_private.business_manager() or r='sales_operations') then raise exception 'Management or assigned Sales required';end if;
 if p_kind in('company_meta','commission','source_link') and not portal_private.business_manager() then raise exception 'Management required';end if;
 if p_kind in('deal','commission','contact','company_meta') and p_company is null then raise exception 'Select an existing canonical company';end if;
 if p_kind='deal' and p_deal is not null then raise exception 'Deal cannot have parent deal';end if;
 allowed:=case p_kind
 when 'lead' then array['title','company_name','contact_name','email','country','requester_role','product','quantity','source','status','notes','owner_id']
 when 'deal' then array['title','product','quantity','specification','seller_id','broker_id','origin','destination','incoterm','unit_price','price_unit','currency','payment_terms','delivery_from','delivery_to','stage','next_action','next_due','owner_id','closed_reason']
 when 'task' then array['title','due','owner_id','done','notes']
 when 'activity' then array['title','type','text','at','department']
 when 'contact' then array['title','name','email','phone','function','notes']
 when 'commission' then array['title','broker_id','represents','mandate_status','mandate_expires','mandate_note','beneficiary','basis','rate','currency','condition','status']
 when 'company_meta' then array['title','roles','owner_id','next_action','notes']
 when 'source_link' then array['title','source_type','source_id','recipient'] end;
 foreach key in array allowed loop if p_data?key then normalized:=normalized||jsonb_build_object(key,p_data->key);end if;end loop;
 if coalesce(length(trim(normalized->>'title')),0) not between 1 and 200 then raise exception 'Title required (1–200 characters)';end if;
 if exists(select 1 from jsonb_each(normalized) e where jsonb_typeof(e.value) not in('string','boolean','array','null')) then raise exception 'Invalid field type';end if;
 if normalized?'owner_id' and coalesce(normalized->>'owner_id','')<>'' then ownerid:=(normalized->>'owner_id')::uuid;if not exists(select 1 from public.portal_members m left join public.portal_staff s on s.user_id=m.user_id where m.user_id=ownerid and m.active and (m.is_admin or s.active) and (m.is_admin or (m.is_staff and (p_company is null or exists(select 1 from public.portal_company_members cm join public.portal_staff_clients sc on sc.client_user_id=cm.user_id where cm.company_id=p_company and sc.staff_user_id=m.user_id and sc.active))))) then raise exception 'Owner must be an active assigned Nexora employee';end if;end if;
 if p_kind='activity' then dept:=coalesce(normalized->>'department','general');if dept not in('general','legal','finance') or (dept<>'general' and not(portal_private.business_manager() or r=dept)) then raise exception 'Department access required';end if;if coalesce(length(trim(normalized->>'text')),0) not between 1 and 8000 then raise exception 'Activity text required';end if;end if;
 if p_id is not null and old.department<>dept then raise exception 'Activity confidentiality cannot be silently changed';end if;
 if p_kind='contact' and (coalesce(length(trim(normalized->>'name')),0)=0 or coalesce(normalized->>'email','') !~ '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$') then raise exception 'Contact name and valid email required';end if;
 if p_kind='company_meta' then if jsonb_typeof(normalized->'roles') is distinct from 'array' or jsonb_array_length(normalized->'roles')>4 or exists(select 1 from jsonb_array_elements_text(normalized->'roles') v where v not in('client','supplier','broker','introducer')) then raise exception 'Valid company roles required';end if;end if;
 if p_kind='deal' then
 stage:=coalesce(normalized->>'stage','new');if stage not in('new','qualification','verification','offer','negotiation','contract','execution','completed','lost','rejected') then raise exception 'Invalid deal stage';end if;
 if coalesce(length(trim(normalized->>'product')),0)=0 or coalesce(length(trim(normalized->>'quantity')),0)=0 then raise exception 'Product and quantity required';end if;
 if coalesce(normalized->>'currency','') not in('EUR','USD','GBP') then raise exception 'Currency required';end if;
 if coalesce(normalized->>'unit_price','')<>'' and normalized->>'unit_price' !~ '^[0-9]+([.][0-9]{1,4})?$' then raise exception 'Invalid unit price';end if;
 if coalesce(normalized->>'next_due','')<>'' then perform (normalized->>'next_due')::date;end if;
 if coalesce(normalized->>'delivery_from','')<>'' then perform (normalized->>'delivery_from')::date;end if;
 if coalesce(normalized->>'delivery_to','')<>'' then perform (normalized->>'delivery_to')::date;end if;
 if nullif(normalized->>'delivery_from','') is not null and nullif(normalized->>'delivery_to','') is not null and (normalized->>'delivery_to')::date<(normalized->>'delivery_from')::date then raise exception 'Invalid delivery window';end if;
 seller:=nullif(normalized->>'seller_id','')::uuid;broker:=nullif(normalized->>'broker_id','')::uuid;
 if seller is not null and not portal_private.crm_company_allowed(seller) then raise exception 'Seller must be accessible';end if;
 if broker is not null and not portal_private.crm_company_allowed(broker) then raise exception 'Broker must be accessible';end if;
 if stage in('lost','rejected') and coalesce(length(trim(normalized->>'closed_reason')),0)<3 then raise exception 'Closing reason required';end if;
 if stage in('contract','execution','completed') then
  if not portal_private.business_manager() then raise exception 'Management approval required for contract and execution';end if;
  if not exists(select 1 from public.portal_companies where id=p_company and status='approved' and access_state='active') or seller is null or not exists(select 1 from public.portal_companies where id=seller and status='approved' and access_state='active') then raise exception 'Approved active buyer and seller required';end if;
  if coalesce(normalized->>'specification','')='' or coalesce(normalized->>'origin','')='' or coalesce(normalized->>'incoterm','')='' or coalesce(normalized->>'payment_terms','')='' or coalesce(normalized->>'unit_price','')='' or (normalized->>'unit_price')::numeric<=0 then raise exception 'Complete commercial terms first';end if;
  if coalesce(normalized->>'delivery_from','')='' or coalesce(normalized->>'delivery_to','')='' or coalesce(normalized->>'destination','')='' then raise exception 'Delivery window and destination required';end if;
  if broker is not null and not exists(select 1 from public.portal_crm_items m where m.kind='commission' and m.deal_id=p_id and not m.archived and m.data->>'broker_id'=broker::text and m.data->>'status'='approved' and (m.data->>'represents'='introducer' or (m.data->>'mandate_status'='verified' and nullif(m.data->>'mandate_expires','')::date>=current_date))) then raise exception 'Approved commission and valid broker mandate required';end if;
  if stage in('execution','completed') and not exists(select 1 from public.portal_crm_items l join public.spa_agreements a on a.id=nullif(l.data->>'source_id','')::uuid where l.kind='source_link' and l.deal_id=p_id and l.data->>'source_type'='spa' and a.company_id=p_company and a.status='completed' and not l.archived) then raise exception 'Completed canonical SPA linked to this deal required';end if;
 end if;
 end if;
 if p_kind='task' then if coalesce(normalized->>'due','')='' then raise exception 'Task due date required';end if;perform (normalized->>'due')::date;if normalized?'done' and jsonb_typeof(normalized->'done')<>'boolean' then raise exception 'Invalid done flag';end if;end if;
 if p_kind='commission' then
 if p_deal is null or coalesce(normalized->>'represents','') not in('buyer','seller','introducer') or coalesce(normalized->>'basis','') not in('mt','barrel','fixed','percentage') or coalesce(normalized->>'currency','') not in('EUR','USD','GBP') or coalesce(normalized->>'status','') not in('draft','review','approved') then raise exception 'Complete commission fields';end if;
 broker:=nullif(normalized->>'broker_id','')::uuid;if broker is null or not portal_private.crm_company_allowed(broker) then raise exception 'Accessible broker required';end if;
 if coalesce(normalized->>'rate','')<>'' and normalized->>'rate' !~ '^[0-9]+([.][0-9]{1,4})?$' then raise exception 'Invalid commission rate';end if;
 if normalized->>'status'='approved' and (coalesce(normalized->>'rate','')='' or (normalized->>'rate')::numeric<=0 or coalesce(length(trim(normalized->>'condition')),0)<3 or coalesce(length(trim(normalized->>'beneficiary')),0)<3 or (normalized->>'represents'<>'introducer' and (normalized->>'mandate_status' is distinct from 'verified' or coalesce(length(trim(normalized->>'mandate_note')),0)<8 or nullif(normalized->>'mandate_expires','')::date is null or (normalized->>'mandate_expires')::date<current_date))) then raise exception 'Complete verified mandate and commission approval required';end if;
 if normalized->>'basis'='percentage' and nullif(normalized->>'rate','')::numeric>100 then raise exception 'Percentage above 100';end if;
 end if;
 if p_source_quote is not null then
 if p_kind<>'deal' or not exists(select 1 from public.portal_quote_requests q where q.id=p_source_quote and (portal_private.business_manager() or portal_private.staff_client_allowed(q.recipient)) and (q.company_id=p_company or q.company_id is null or q.company_id in(seller,broker))) then raise exception 'Accessible matching source request required';end if;
 if p_id is null then select * into saved from public.portal_crm_items where source_quote=p_source_quote and kind='deal';if found then if not portal_private.crm_item_allowed(saved.company_id,saved.department,saved.kind) then raise exception 'Source already converted';end if;return saved;end if;end if;
 end if;
 if p_kind='source_link' then raise exception 'Use crm_link_source for validated canonical links';end if;
 if p_id is null then insert into public.portal_crm_items(kind,company_id,deal_id,department,data,source_quote,created_by,updated_by) values(p_kind,p_company,p_deal,dept,normalized,p_source_quote,auth.uid(),auth.uid()) returning * into saved;
 else update public.portal_crm_items set data=normalized,revision=revision+1,updated_by=auth.uid(),updated_at=now() where id=p_id returning * into saved;end if;
 insert into portal_private.crm_events(item_id,actor,event,revision,details) values(saved.id,auth.uid(),'save_'||p_kind,saved.revision,jsonb_build_object('company',p_company,'deal',p_deal));return saved;
end;$function$;

CREATE OR REPLACE FUNCTION public.crm_archive(p_id uuid, p_revision integer, p_archived boolean)
 RETURNS void
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare i public.portal_crm_items;
begin
 if not portal_private.crm_internal() or not portal_private.business_manager() then raise exception 'Management with MFA required';end if;select * into i from public.portal_crm_items where id=p_id for update;if not found or i.revision<>p_revision then raise exception 'Record changed; refresh';end if;
 update public.portal_crm_items set archived=p_archived,revision=revision+1,updated_by=auth.uid(),updated_at=now() where id=p_id;
 if i.kind='deal' and p_archived then update public.portal_crm_deal_access set active=false,revision=revision+1,updated_at=now() where deal_id=i.id;end if;
 insert into portal_private.crm_events(item_id,actor,event,revision) values(i.id,auth.uid(),case when p_archived then 'archive' else 'restore' end,i.revision+1);
end;$function$;

CREATE OR REPLACE FUNCTION public.crm_link_source(p_deal uuid, p_revision integer, p_type text, p_source uuid)
 RETURNS uuid
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d public.portal_crm_items;rec jsonb;cid uuid;rid uuid;
begin
 if not portal_private.crm_internal() or not portal_private.business_manager() then raise exception 'Management with MFA required';end if;select * into d from public.portal_crm_items where id=p_deal and kind='deal' and not archived for update;if not found or d.revision<>p_revision then raise exception 'Deal changed; refresh';end if;
 if p_type='spa' then select company_id into cid from public.spa_agreements where id=p_source;
 elsif p_type='fco' then select company_id into cid from public.fco_agreements where id=p_source;
 elsif p_type='jv' then select company_id into cid from public.jv_agreements where id=p_source;
 elsif p_type='commission' then select cm.company_id into cid from public.commission_agreements a join public.portal_company_members cm on cm.user_id=coalesce(a.client_user_id,a.recipient) where a.id=p_source;
 elsif p_type='finance' then select cm.company_id into cid from public.portal_finance_concepts f join public.portal_company_members cm on cm.user_id=f.recipient where f.id=p_source and not f.archived;
 else raise exception 'Unsupported canonical source';end if;
 if cid is null or cid<>d.company_id then raise exception 'Canonical agreement must belong to this company';end if;
 insert into public.portal_crm_items(kind,company_id,deal_id,data,created_by,updated_by) values('source_link',cid,d.id,jsonb_build_object('title',upper(p_type),'source_type',p_type,'source_id',p_source),auth.uid(),auth.uid()) on conflict(deal_id,(data->>'source_type'),(data->>'source_id')) where kind='source_link' do update set archived=false,revision=public.portal_crm_items.revision+1,updated_by=auth.uid(),updated_at=now() returning id into rid;
 insert into portal_private.crm_events(item_id,actor,event,details) values(rid,auth.uid(),'link_canonical_source',jsonb_build_object('deal',d.id,'kind',p_type,'source',p_source));return rid;
end;$function$;

CREATE OR REPLACE FUNCTION public.crm_convert_lead(p_lead uuid, p_revision integer, p_company uuid, p_data jsonb)
 RETURNS portal_crm_items
 LANGUAGE plpgsql
 SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare l public.portal_crm_items;d public.portal_crm_items;r text;
begin
 if not portal_private.crm_internal() then raise exception 'Active Nexora employee required';end if;
 select role into r from public.portal_staff where user_id=auth.uid() and active;if not(portal_private.business_manager() or r='sales_operations') then raise exception 'Management or assigned Sales required';end if;
 select * into l from public.portal_crm_items where id=p_lead and kind='lead' for update;if not found or not portal_private.crm_item_allowed(l.company_id,l.department,l.kind) then raise exception 'Accessible lead required';end if;
 if l.data?'converted_deal' then select * into d from public.portal_crm_items where id=(l.data->>'converted_deal')::uuid and kind='deal';if not found or not portal_private.crm_item_allowed(d.company_id,d.department,d.kind) then raise exception 'Converted deal not accessible';end if;return d;end if;
 if l.archived or l.revision<>p_revision then raise exception 'Lead changed; refresh';end if;
 if l.company_id is not null and l.company_id<>p_company and l.company_id is distinct from nullif(p_data->>'seller_id','')::uuid and l.company_id is distinct from nullif(p_data->>'broker_id','')::uuid then raise exception 'Link requester to buyer, seller or broker explicitly';end if;
 select * into d from public.crm_save(null,null,'deal',p_company,null,p_data,null);
 update public.portal_crm_items set data=data||jsonb_build_object('status','converted','converted_deal',d.id),archived=true,revision=revision+1,updated_by=auth.uid(),updated_at=now() where id=l.id;
 insert into portal_private.crm_events(item_id,actor,event,revision,details) values(l.id,auth.uid(),'convert_lead',l.revision+1,jsonb_build_object('deal',d.id,'company',p_company));return d;
end;$function$;

CREATE OR REPLACE FUNCTION public.crm_sources(p_company uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r text;
begin
 if not portal_private.crm_company_allowed(p_company) then raise exception 'Assigned company required';end if;select role into r from public.portal_staff where user_id=auth.uid() and active;
 return jsonb_build_object('agreements',case when portal_private.business_manager() or r in('legal','finance') then coalesce((select jsonb_agg(v) from (
 select jsonb_build_object('kind','spa','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','spa-agreements.html?agreement='||a.id) v from public.spa_agreements a where a.company_id=p_company
 union all select jsonb_build_object('kind','fco','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','fco-agreements.html?agreement='||a.id) from public.fco_agreements a where a.company_id=p_company
 union all select jsonb_build_object('kind','jv','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','jv-agreements.html?agreement='||a.id) from public.jv_agreements a where a.company_id=p_company and (portal_private.business_manager() or r='legal')
 union all select jsonb_build_object('kind','commission','id',a.id,'reference',a.transaction_code,'status',a.status,'revision',a.revision,'url','commission-agreements.html?agreement='||a.id) from public.commission_agreements a join public.portal_company_members cm on cm.user_id=coalesce(a.client_user_id,a.recipient) where cm.company_id=p_company
 )q),'[]'::jsonb) else '[]'::jsonb end,
 'finance',case when portal_private.business_manager() or r='finance' then coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'kind',f.kind,'reference',f.data->>'reference','currency',f.data->>'currency','total',f.total,'archived',f.archived,'revision',f.revision)) from public.portal_finance_concepts f join public.portal_company_members cm on cm.user_id=f.recipient where cm.company_id=p_company and not f.archived),'[]'::jsonb) else '[]'::jsonb end,
 'uploads',case when portal_private.business_manager() then coalesce((select jsonb_agg(jsonb_build_object('id',s.id,'title',s.title,'status',s.status)) from public.portal_submissions s join public.portal_company_members cm on cm.user_id=s.user_id where cm.company_id=p_company),'[]'::jsonb) else '[]'::jsonb end);
end;$function$;

CREATE OR REPLACE FUNCTION public.crm_deal_finance(p_deal uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare d public.portal_crm_items;begin
 select * into d from public.portal_crm_items where id=p_deal and kind='deal' and not archived;
 if not found or not portal_private.crm_item_allowed(d.company_id,'finance','deal') then raise exception 'Assigned Finance access with MFA required';end if;
 return jsonb_build_object('concepts',coalesce((select jsonb_agg(jsonb_build_object('id',f.id,'kind',f.kind,'direction',f.data->>'direction','reference',f.data->>'reference','currency',f.data->>'currency','net',f.net,'total',f.total)) from public.portal_crm_items l join public.portal_finance_concepts f on f.id=(l.data->>'source_id')::uuid where l.kind='source_link' and l.deal_id=p_deal and l.data->>'source_type'='finance' and not l.archived and not f.archived),'[]'::jsonb),
 'invoices',case when portal_private.business_manager() then coalesce((select jsonb_agg(jsonb_build_object('source_id',f.id,'invoice_id',i->>'id','number',i->>'number','status',i->>'status','currency',i->>'currency','net_cents',i->'snapshot'->>'subtotal_cents','total_cents',i->'snapshot'->>'total_cents','due',i->'snapshot'->>'due_date')) from public.portal_crm_items l join public.portal_finance_concepts f on f.id=(l.data->>'source_id')::uuid join public.admin_billing_external_sources x on x.source='nexint:'||f.id::text and x.owner=auth.uid() join public.admin_billing_workspaces w on w.owner=x.owner cross join lateral jsonb_array_elements(w.data->'invoices')i where l.kind='source_link' and l.deal_id=p_deal and l.data->>'source_type'='finance' and not l.archived and i->>'id'=x.invoice_id::text),'[]'::jsonb) else '[]'::jsonb end);
end;$function$;

CREATE OR REPLACE FUNCTION public.crm_state()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare result jsonb;
begin
 if not portal_private.crm_internal() then raise exception 'Active Nexora employee with MFA required';end if;
 return jsonb_build_object('schema_version',1,'admin',portal_private.is_admin(),'business_manager',portal_private.business_manager(),'role',case when portal_private.is_admin() then 'management' else (select role from public.portal_staff where user_id=auth.uid() and active) end,
 'companies',coalesce((select jsonb_agg(jsonb_build_object('id',c.id,'version',c.version,'status',c.status,'access_state',c.access_state,
 'name',c.details->>'B_COMPANY','country',c.details->>'B_COUNTRY','registration',c.details->>'B_REGISTRATION','address',c.details->>'B_ADDRESS','email',c.details->>'B_EMAIL','phone',c.details->>'B_PHONE','representative',c.details->>'B_REPRESENTATIVE','title',c.details->>'B_TITLE') order by c.details->>'B_COMPANY') from public.portal_companies c where portal_private.crm_company_allowed(c.id)),'[]'::jsonb),
 'accounts',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'company_id',cm.company_id,'email',m.email,'active',m.active)) from public.portal_company_members cm join public.portal_members m on m.user_id=cm.user_id where not m.is_admin and not m.is_staff and portal_private.crm_company_allowed(cm.company_id)),'[]'::jsonb),
 'representatives',coalesce((select jsonb_agg(jsonb_build_object('company_id',r.company_id,'user_id',r.user_id,'name',r.name,'title',r.title,'active',r.active,'authority_verified',r.authority_verified)) from public.portal_company_representatives r where portal_private.crm_company_allowed(r.company_id)),'[]'::jsonb),
 'broker_links',coalesce((select jsonb_agg(jsonb_build_object('client',bc.client_user_id,'broker',bc.broker_user_id,'active',bc.active,'client_company',cc.company_id,'broker_company',cb.company_id)) from public.portal_broker_clients bc join public.portal_company_members cc on cc.user_id=bc.client_user_id left join public.portal_company_members cb on cb.user_id=bc.broker_user_id where portal_private.crm_company_allowed(cc.company_id) and (portal_private.is_admin() or portal_private.staff_client_allowed(bc.client_user_id))),'[]'::jsonb),
 'staff',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'name',coalesce(s.display_name,m.email),'role',case when m.is_admin then 'management' else s.role end)) from public.portal_members m left join public.portal_staff s on s.user_id=m.user_id where m.active and (m.is_admin or s.active) and (m.is_admin or m.is_staff)),'[]'::jsonb),
 'items',coalesce((select jsonb_agg(to_jsonb(i) order by i.updated_at desc) from public.portal_crm_items i where portal_private.crm_item_allowed(i.company_id,i.department,i.kind)),'[]'::jsonb),
 'quotes',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'reference',q.reference,'status',q.status,'revision',q.revision,'company_id',q.company_id,'recipient',q.recipient,'email',q.email,'transaction',q.transaction,'created_at',q.created_at) order by q.created_at desc) from public.portal_quote_requests q where portal_private.business_manager() or (q.company_id is not null and portal_private.crm_company_allowed(q.company_id)) or (q.recipient is not null and portal_private.staff_client_allowed(q.recipient))),'[]'::jsonb),
 'grants',case when portal_private.is_admin() then coalesce((select jsonb_agg(to_jsonb(g)) from public.portal_crm_deal_access g),'[]'::jsonb) else '[]'::jsonb end,
 'audit',case when portal_private.is_admin() then coalesce((select jsonb_agg(to_jsonb(e)) from (select id,item_id,actor,event,revision,details,created_at from portal_private.crm_events order by id desc limit 200)e),'[]'::jsonb) else '[]'::jsonb end);
end;$function$;


-- Job titles and planned employees are metadata, never a permission grant.
create table portal_private.staff_leadership_profiles(
 email text primary key check(email=lower(email)),display_name text not null,
 title text not null check(title in ('CEO','CFO')),intended_role text not null check(intended_role in ('management','director')),
 created_at timestamptz not null default now()
);
alter table portal_private.staff_leadership_profiles enable row level security;
revoke all on portal_private.staff_leadership_profiles from public,anon,authenticated,service_role;

CREATE OR REPLACE FUNCTION portal_private.staff_client_allowed(p_client uuid, p_role text DEFAULT NULL::text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select portal_private.session_mfa_allowed() and portal_private.is_active() and
 (portal_private.is_admin() or (portal_private.is_director() and exists(
 select 1 from public.portal_members c where c.user_id=p_client and c.active and not c.is_admin and not c.is_staff
 and not exists(select 1 from public.portal_company_members cm join public.portal_companies co on co.id=cm.company_id where cm.user_id=c.user_id and co.access_state<>'active')
 )) or exists(
  select 1 from public.portal_staff s join public.portal_staff_clients a on a.staff_user_id=s.user_id
  join public.portal_members c on c.user_id=a.client_user_id
  where s.user_id=auth.uid() and s.active and a.active and a.client_user_id=p_client and c.active and not c.is_admin and not c.is_staff
  and (p_role is null or s.role=p_role)
  and not exists(select 1 from public.portal_company_members cm join public.portal_companies co on co.id=cm.company_id where cm.user_id=c.user_id and co.access_state<>'active')
 ));
$function$;

CREATE OR REPLACE FUNCTION public.staff_client_file(p_client uuid)
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
declare r text;result jsonb;
begin
 if not portal_private.staff_client_allowed(p_client) then raise exception 'Assigned client required';end if;
 select role into r from public.portal_staff where user_id=auth.uid() and active;
 select jsonb_build_object('email',email) into result from public.portal_members where user_id=p_client;
 result:=result||jsonb_build_object('requests',coalesce((select jsonb_agg(jsonb_build_object('id',q.id,'reference',q.reference,'status',q.status,'revision',q.revision,'transaction',q.transaction) order by q.created_at desc) from public.portal_quote_requests q where q.recipient=p_client),'[]'::jsonb),
 'reviews',coalesce((select jsonb_agg(jsonb_build_object('category',v.category,'note',v.note,'at',v.created_at) order by v.created_at desc) from public.portal_staff_reviews v where v.client_user_id=p_client and (portal_private.business_manager() or v.category=r)),'[]'::jsonb));
 if r in ('legal','finance') or portal_private.business_manager() then
  result:=result||jsonb_build_object('agreements',coalesce((select jsonb_agg(v) from (
   select jsonb_build_object('kind','spa','id',a.id,'reference',a.transaction_code,'status',a.status,'data',a.data) v from public.spa_agreements a where a.recipient=p_client
   union all select jsonb_build_object('kind','fco','id',a.id,'reference',a.transaction_code,'status',a.status,'data',a.data) from public.fco_agreements a where a.recipient=p_client
   union all select jsonb_build_object('kind','jv','id',a.id,'reference',a.transaction_code,'status',a.status,'data',a.data) from public.jv_agreements a where a.recipient=p_client and (r='legal' or portal_private.business_manager())
   union all select jsonb_build_object('kind','commission','id',a.id,'reference',a.transaction_code,'status',a.status,'data',a.data) from public.commission_agreements a where coalesce(a.client_user_id,a.recipient)=p_client
  ) q),'[]'::jsonb));
 end if;return result;
end;$function$;

CREATE OR REPLACE FUNCTION portal_private.operational_allowed(p_kind text, p_company uuid, p_employee uuid, p_department text)
 RETURNS boolean
 LANGUAGE sql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
 select portal_private.is_active() and portal_private.session_mfa_allowed() and
 case when p_kind in('leave','expense') then portal_private.hr_manager() or exists(select 1 from public.portal_hr_employees where id=p_employee and account_id=auth.uid() and not archived)
 when p_kind in('bank_entry','allocation') then portal_private.is_admin()
 else portal_private.crm_company_allowed(p_company) and (portal_private.business_manager() or exists(select 1 from public.portal_staff where user_id=auth.uid() and active and (p_department='general' or role=p_department))) end;
$function$;

CREATE OR REPLACE FUNCTION public.staff_directory()
 RETURNS jsonb
 LANGUAGE plpgsql
 STABLE SECURITY DEFINER
 SET search_path TO ''
AS $function$
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Management with MFA required';end if;
 return jsonb_build_object(
 'leadership',coalesce((select jsonb_agg(jsonb_build_object('email',p.email,'name',p.display_name,'title',p.title,'intended_role',p.intended_role,'account_exists',m.user_id is not null,'active',coalesce(m.active,false),'actual_role',case when m.is_admin then 'management' else st.role end,'mfa_enrolled',exists(select 1 from auth.mfa_factors f where f.user_id=m.user_id and f.status='verified')) order by p.title desc) from portal_private.staff_leadership_profiles p left join public.portal_members m on lower(m.email)=p.email left join public.portal_staff st on st.user_id=m.user_id),'[]'::jsonb),
 'staff',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'email',m.email,'name',coalesce(s.display_name,m.email),'role',coalesce(s.role,'management'),'active',m.active and coalesce(s.active,true),'revision',s.revision,'managed',s.user_id is not null,'archived_at',s.archived_at) order by m.email) from public.portal_members m left join public.portal_staff s on s.user_id=m.user_id where m.is_staff or m.is_admin),'[]'::jsonb),
 'accounts',coalesce((select jsonb_agg(jsonb_build_object('user_id',m.user_id,'email',m.email) order by m.email) from public.portal_members m where not m.is_admin and not m.is_staff),'[]'::jsonb),
 'assignments',coalesce((select jsonb_agg(to_jsonb(a)) from public.portal_staff_clients a),'[]'::jsonb),
 'invitations',coalesce((select jsonb_agg(jsonb_build_object('email',i.email,'role',i.role,'state',i.state,'created_at',i.created_at) order by i.created_at desc) from portal_private.staff_invites i),'[]'::jsonb),
 'reviews',coalesce((select jsonb_agg(to_jsonb(v)) from (select r.id,r.category,r.note,r.created_at,m.email as employee,c.email as client from public.portal_staff_reviews r join public.portal_members m on m.user_id=r.actor join public.portal_members c on c.user_id=r.client_user_id order by r.created_at desc limit 50) v),'[]'::jsonb));
end;$function$;

commit;
