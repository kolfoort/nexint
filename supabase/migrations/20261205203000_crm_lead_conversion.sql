begin;
create or replace function public.crm_save(p_id uuid,p_revision integer,p_kind text,p_company uuid,p_deal uuid,p_data jsonb,p_source_quote uuid default null) returns public.portal_crm_items language plpgsql security definer set search_path='' as $$
declare old public.portal_crm_items;saved public.portal_crm_items;parent public.portal_crm_items;normalized jsonb:='{}';key text;allowed text[];dept text:='general';r text;ownerid uuid;buyer uuid;seller uuid;broker uuid;stage text;
begin
 if not portal_private.crm_internal() then raise exception 'Nexora employee with MFA required';end if;
 select role into r from public.portal_staff where user_id=auth.uid() and active;
 if p_kind not in('lead','deal','task','activity','contact','commission','company_meta','source_link') or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>30000 then raise exception 'Invalid CRM record';end if;
 if p_id is not null then select * into old from public.portal_crm_items where id=p_id for update;if not found or old.archived or old.revision<>p_revision or old.kind<>p_kind or not portal_private.crm_item_allowed(old.company_id,old.department,old.kind) then raise exception 'Record changed or not accessible; refresh';end if;if old.kind='lead' and old.data?'converted_deal' then raise exception 'Converted lead is immutable; open its deal';end if;if old.company_id is distinct from p_company or old.deal_id is distinct from p_deal then raise exception 'Dossier links cannot be silently changed';end if;end if;
 if not portal_private.crm_item_allowed(p_company,'general',p_kind) then raise exception 'Assigned dossier required';end if;
 if p_company is not null and not exists(select 1 from public.portal_companies where id=p_company) then raise exception 'Canonical company required';end if;
 if p_deal is not null then select * into parent from public.portal_crm_items where id=p_deal and kind='deal' and not archived;if not found or parent.company_id is distinct from p_company or not portal_private.crm_item_allowed(parent.company_id,parent.department,'deal') then raise exception 'Deal must match accessible dossier';end if;end if;
 if p_kind in('deal','lead','contact','company_meta','source_link') and not (portal_private.is_admin() or r='sales_operations') then raise exception 'Management or assigned Sales required';end if;
 if p_kind in('company_meta','commission','source_link') and not portal_private.is_admin() then raise exception 'Management required';end if;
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
 if p_kind='activity' then dept:=coalesce(normalized->>'department','general');if dept not in('general','legal','finance') or (dept<>'general' and not(portal_private.is_admin() or r=dept)) then raise exception 'Department access required';end if;if coalesce(length(trim(normalized->>'text')),0) not between 1 and 8000 then raise exception 'Activity text required';end if;end if;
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
  if not portal_private.is_admin() then raise exception 'Management approval required for contract and execution';end if;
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
 if p_kind<>'deal' or not exists(select 1 from public.portal_quote_requests q where q.id=p_source_quote and (portal_private.is_admin() or portal_private.staff_client_allowed(q.recipient)) and (q.company_id=p_company or q.company_id is null or q.company_id in(seller,broker))) then raise exception 'Accessible matching source request required';end if;
 if p_id is null then select * into saved from public.portal_crm_items where source_quote=p_source_quote and kind='deal';if found then if not portal_private.crm_item_allowed(saved.company_id,saved.department,saved.kind) then raise exception 'Source already converted';end if;return saved;end if;end if;
 end if;
 if p_kind='source_link' then raise exception 'Use crm_link_source for validated canonical links';end if;
 if p_id is null then insert into public.portal_crm_items(kind,company_id,deal_id,department,data,source_quote,created_by,updated_by) values(p_kind,p_company,p_deal,dept,normalized,p_source_quote,auth.uid(),auth.uid()) returning * into saved;
 else update public.portal_crm_items set data=normalized,revision=revision+1,updated_by=auth.uid(),updated_at=now() where id=p_id returning * into saved;end if;
 insert into portal_private.crm_events(item_id,actor,event,revision,details) values(saved.id,auth.uid(),'save_'||p_kind,saved.revision,jsonb_build_object('company',p_company,'deal',p_deal));return saved;
end;$$;

create function public.crm_convert_lead(p_lead uuid,p_revision integer,p_company uuid,p_data jsonb) returns public.portal_crm_items language plpgsql security definer set search_path='' as $$
declare l public.portal_crm_items;d public.portal_crm_items;r text;
begin
 if not portal_private.crm_internal() then raise exception 'Active Nexora employee required';end if;
 select role into r from public.portal_staff where user_id=auth.uid() and active;if not(portal_private.is_admin() or r='sales_operations') then raise exception 'Management or assigned Sales required';end if;
 select * into l from public.portal_crm_items where id=p_lead and kind='lead' for update;if not found or not portal_private.crm_item_allowed(l.company_id,l.department,l.kind) then raise exception 'Accessible lead required';end if;
 if l.data?'converted_deal' then select * into d from public.portal_crm_items where id=(l.data->>'converted_deal')::uuid and kind='deal';if not found or not portal_private.crm_item_allowed(d.company_id,d.department,d.kind) then raise exception 'Converted deal not accessible';end if;return d;end if;
 if l.archived or l.revision<>p_revision then raise exception 'Lead changed; refresh';end if;
 if l.company_id is not null and l.company_id<>p_company and l.company_id is distinct from nullif(p_data->>'seller_id','')::uuid and l.company_id is distinct from nullif(p_data->>'broker_id','')::uuid then raise exception 'Link requester to buyer, seller or broker explicitly';end if;
 select * into d from public.crm_save(null,null,'deal',p_company,null,p_data,null);
 update public.portal_crm_items set data=data||jsonb_build_object('status','converted','converted_deal',d.id),archived=true,revision=revision+1,updated_by=auth.uid(),updated_at=now() where id=l.id;
 insert into portal_private.crm_events(item_id,actor,event,revision,details) values(l.id,auth.uid(),'convert_lead',l.revision+1,jsonb_build_object('deal',d.id,'company',p_company));return d;
end;$$;
revoke all on function public.crm_convert_lead(uuid,integer,uuid,jsonb) from public,anon,service_role;
grant execute on function public.crm_convert_lead(uuid,integer,uuid,jsonb) to authenticated;

commit;
