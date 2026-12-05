begin;
-- Additive operational records. Canonical contracts, invoices and payment status remain authoritative.
alter table public.portal_hr_employees add column account_id uuid unique references public.portal_members(user_id);
create table public.portal_operational_records(
 id uuid primary key default gen_random_uuid(),kind text not null check(kind in('compliance','shipment','communication','commercial','bank_entry','allocation','leave','expense')),
 company_id uuid references public.portal_companies(id),deal_id uuid references public.portal_crm_items(id),employee_id uuid references public.portal_hr_employees(id),
 department text not null default 'general' check(department in('general','legal','finance','hr')),
 revision integer not null default 1,archived boolean not null default false,
 data jsonb not null check(jsonb_typeof(data)='object' and octet_length(data::text)<=20000),
 created_by uuid not null references public.portal_members(user_id),updated_by uuid not null references public.portal_members(user_id),created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create index operational_company on public.portal_operational_records(company_id,deal_id,kind);
create index operational_employee on public.portal_operational_records(employee_id,kind);
create unique index operational_commercial on public.portal_operational_records(deal_id) where kind='commercial' and not archived;
create unique index operational_bank_reference on public.portal_operational_records(created_by,(data->>'account'),(data->>'reference')) where kind='bank_entry' and not archived;
create table portal_private.operational_events(id bigint generated always as identity primary key,actor uuid not null,record_id uuid,event text not null,revision integer,details jsonb not null default '{}',created_at timestamptz not null default now());
alter table public.portal_operational_records enable row level security;alter table portal_private.operational_events enable row level security;
revoke all on public.portal_operational_records,portal_private.operational_events from public,anon,authenticated,service_role;
create function portal_private.operational_allowed(p_kind text,p_company uuid,p_employee uuid,p_department text) returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.is_active() and portal_private.session_mfa_allowed() and
 case when p_kind in('leave','expense') then portal_private.hr_manager() or exists(select 1 from public.portal_hr_employees where id=p_employee and account_id=auth.uid() and not archived)
 when p_kind in('bank_entry','allocation') then portal_private.is_admin()
 else portal_private.crm_company_allowed(p_company) and (portal_private.is_admin() or exists(select 1 from public.portal_staff where user_id=auth.uid() and active and (p_department='general' or role=p_department))) end;
$$;
revoke all on function portal_private.operational_allowed(text,uuid,uuid,text) from public,anon,authenticated,service_role;
create function public.operational_state() returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.is_active() or not portal_private.session_mfa_allowed() then raise exception 'Active account with MFA required';end if;
 return jsonb_build_object('manager',portal_private.hr_manager(),'admin',portal_private.is_admin(),
 'records',coalesce((select jsonb_agg(to_jsonb(r) order by r.updated_at desc) from public.portal_operational_records r where portal_private.operational_allowed(r.kind,r.company_id,r.employee_id,r.department) and (r.kind not in('bank_entry','allocation') or r.created_by=auth.uid())),'[]'::jsonb),
 'employees',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'name',e.name,'account_id',e.account_id,'archived',e.archived)) from public.portal_hr_employees e where portal_private.hr_manager() or (e.account_id=auth.uid() and not e.archived)),'[]'::jsonb),
 'approvals',case when portal_private.is_admin() then coalesce((select jsonb_agg(x) from (select 'spa' as kind,id,transaction_code as reference from public.spa_agreements where status='awaiting_approval' union all select 'fco',id,transaction_code from public.fco_agreements where status='awaiting_approval' union all select 'jv',id,transaction_code from public.jv_agreements where status='awaiting_approval')x),'[]'::jsonb) else '[]'::jsonb end,
 'invoices',case when portal_private.is_admin() then coalesce((select jsonb_agg(jsonb_build_object('id',i->>'id','number',i->>'number','currency',i->>'currency','status',i->>'status','net_cents',i->'snapshot'->>'subtotal_cents','total_cents',i->'snapshot'->>'total_cents','due',i->'snapshot'->>'due_date')) from public.admin_billing_workspaces w cross join lateral jsonb_array_elements(w.data->'invoices')i where w.owner=auth.uid() and i->>'status' in('issued','paid')),'[]'::jsonb) else '[]'::jsonb end);
end;$$;
create function public.hr_link_account(p_employee uuid,p_revision integer,p_account uuid) returns void language plpgsql security definer set search_path='' as $$begin
 if not portal_private.hr_manager() then raise exception 'HR Management required';end if;
 if p_account is not null and not exists(select 1 from public.portal_members where user_id=p_account and active and (is_admin or is_staff)) then raise exception 'Active Nexora employee account required';end if;
 update public.portal_hr_employees set account_id=p_account,revision=revision+1,updated_at=now() where id=p_employee and revision=p_revision and not archived;if not found then raise exception 'Employee changed; refresh';end if;
 insert into portal_private.operational_events(actor,record_id,event) values(auth.uid(),p_employee,'employee_account_linked');end;$$;
create function public.operational_save(p_id uuid,p_revision integer,p_kind text,p_company uuid,p_deal uuid,p_employee uuid,p_data jsonb) returns public.portal_operational_records language plpgsql security definer set search_path='' as $$
declare old public.portal_operational_records;saved public.portal_operational_records;v jsonb:='{}';allowed text[];k text;dept text:='general';s text;ownerid uuid;a date;b date;bank public.portal_operational_records;invoice jsonb;amount bigint;used bigint;limit_cents bigint;
begin
 if p_kind not in('compliance','shipment','communication','commercial','bank_entry','allocation','leave','expense') or jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>20000 then raise exception 'Invalid operational record';end if;
 dept:=case when p_kind='compliance' then 'legal' when p_kind in('commercial','bank_entry','allocation') then 'finance' when p_kind in('leave','expense') then 'hr' else coalesce(p_data->>'department','general') end;
 if dept not in('general','legal','finance','hr') or (dept='hr' and p_kind not in('leave','expense')) then raise exception 'Invalid department';end if;
 if not portal_private.operational_allowed(p_kind,p_company,p_employee,dept) then raise exception 'Assigned role and MFA required';end if;
 if p_id is not null then select * into old from public.portal_operational_records where id=p_id for update;if not found or old.archived or old.revision is distinct from p_revision or old.kind<>p_kind or old.company_id is distinct from p_company or old.deal_id is distinct from p_deal or old.employee_id is distinct from p_employee or old.department<>dept then raise exception 'Record changed or scope invalid; refresh';end if;if not portal_private.operational_allowed(old.kind,old.company_id,old.employee_id,old.department) then raise exception 'Access denied';end if;end if;
 if p_kind in('leave','expense') then
 if p_company is not null or p_deal is not null or not exists(select 1 from public.portal_hr_employees where id=p_employee and not archived) then raise exception 'Active employee required';end if;
 if p_id is not null and (old.data->>'status'<>'pending' or (not portal_private.hr_manager() and old.created_by<>auth.uid())) then raise exception 'Only own pending requests can be edited';end if;
 else
 if p_employee is not null then raise exception 'Employee is not a CRM party';end if;
 if p_kind not in('bank_entry','allocation') and (p_company is null or not exists(select 1 from public.portal_companies where id=p_company and access_state='active')) then raise exception 'Active company required';end if;
 if p_deal is not null and not exists(select 1 from public.portal_crm_items where id=p_deal and kind='deal' and company_id=p_company and not archived) then raise exception 'Deal must match company';end if;
 end if;
 if p_kind in('shipment','commercial') and p_deal is null then raise exception 'Deal required';end if;
 if p_kind in('bank_entry','allocation') and (p_company is not null or p_deal is not null or p_id is not null) then raise exception 'Financial entries are immutable; reverse allocations explicitly';end if;
 allowed:=case p_kind
 when 'compliance' then array['title','check_type','status','owner_id','checked_on','expires_on','evidence','notes']
 when 'shipment' then array['title','status','owner_id','quantity','unit','planned_on','delivered_on','inspection','transport_document','exception','notes']
 when 'communication' then array['title','channel','at','from','to','body','document_reference','owner_id']
 when 'commercial' then array['title','currency','revenue_cents','cost_cents','probability','delivery_month','status','owner_id']
 when 'bank_entry' then array['title','account','reference','date','currency','amount_cents','notes']
 when 'allocation' then array['title','bank_id','invoice_id','amount_cents','notes']
 when 'leave' then array['title','starts_on','ends_on','leave_type','notes']
 when 'expense' then array['title','date','currency','amount_cents','receipt_reference','notes'] end;
 foreach k in array allowed loop if p_data?k then if jsonb_typeof(p_data->k) not in('string','null') then raise exception 'Text fields required';end if;v:=v||jsonb_build_object(k,trim(p_data->>k));end if;end loop;
 if coalesce(length(v->>'title'),0) not between 1 and 200 then raise exception 'Title required';end if;
 ownerid:=nullif(v->>'owner_id','')::uuid;if ownerid is not null and not exists(select 1 from public.portal_members m left join public.portal_staff st on st.user_id=m.user_id where m.user_id=ownerid and m.active and (m.is_admin or (m.is_staff and st.active and exists(select 1 from public.portal_company_members cm join public.portal_staff_clients sc on sc.client_user_id=cm.user_id where cm.company_id=p_company and sc.staff_user_id=m.user_id and sc.active)))) then raise exception 'Assigned owner required';end if;
 if p_kind='compliance' then
 if v->>'check_type' is null or v->>'check_type' not in('company','authority','origin','sanctions','other') or v->>'status' is null or v->>'status' not in('pending','passed','failed','expired') then raise exception 'Invalid check';end if;
 a:=nullif(v->>'checked_on','')::date;b:=nullif(v->>'expires_on','')::date;
 if a>current_date or (b is not null and a is not null and b<a) then raise exception 'Invalid check dates';end if;
 if v->>'status'='passed' and (a is null or ownerid is null or coalesce(length(v->>'evidence'),0)=0 or b<current_date) then raise exception 'Passed check requires owner, evidence and valid dates';end if;
 elsif p_kind='shipment' then
 if v->>'status' is null or v->>'status' not in('planned','in_transit','inspection','delivered','exception','cancelled') or coalesce(v->>'quantity','') !~ '^[0-9]+([.][0-9]{1,6})?$' or (v->>'quantity')::numeric<=0 or coalesce(length(v->>'unit'),0)=0 then raise exception 'Valid shipment quantity, unit and status required';end if;
 a:=nullif(v->>'planned_on','')::date;b:=nullif(v->>'delivered_on','')::date;
 if v->>'status'='delivered' and (b is null or b>current_date or coalesce(length(v->>'transport_document'),0)=0 or coalesce(length(v->>'inspection'),0)=0) then raise exception 'Delivery date, inspection and transport evidence required';end if;
 if v->>'status'='exception' and coalesce(length(v->>'exception'),0)=0 then raise exception 'Exception detail required';end if;
 elsif p_kind='communication' then
 if v->>'channel' is null or v->>'channel' not in('email','meeting','call','note') or coalesce(length(v->>'body'),0) not between 1 and 10000 then raise exception 'Communication channel and text required';end if;perform nullif(v->>'at','')::timestamptz;
 elsif p_kind='commercial' then
 if v->>'status' is null or v->>'status' not in('opportunity','contracted','lost') or v->>'currency' is null or v->>'currency' not in('EUR','USD','GBP') or coalesce(v->>'revenue_cents','') !~ '^[0-9]{1,14}$' or coalesce(v->>'cost_cents','') !~ '^[0-9]{1,14}$' or coalesce(v->>'probability','') !~ '^[0-9]{1,3}$' or (v->>'probability')::integer>100 or coalesce(v->>'delivery_month','') !~ '^[0-9]{4}-(0[1-9]|1[0-2])$' then raise exception 'Invalid commercial forecast';end if;
 if v->>'status'='contracted' and not exists(select 1 from public.portal_crm_items l join public.spa_agreements a on a.id=(l.data->>'source_id')::uuid where l.kind='source_link' and l.deal_id=p_deal and l.data->>'source_type'='spa' and not l.archived and a.company_id=p_company and a.status='completed') then raise exception 'Signed company SPA required; forecast is not a contract';end if;
 elsif p_kind='leave' then
 a:=nullif(v->>'starts_on','')::date;b:=nullif(v->>'ends_on','')::date;if a is null or b is null or b<a or b-a>366 or coalesce(v->>'leave_type','') not in('holiday','personal','other') then raise exception 'Valid leave dates and type required';end if;
 perform 1 from public.portal_hr_employees where id=p_employee for update;
 if exists(select 1 from public.portal_operational_records r where r.kind='leave' and r.employee_id=p_employee and not r.archived and r.id is distinct from p_id and r.data->>'status' in('pending','approved') and (r.data->>'starts_on')::date<=b and (r.data->>'ends_on')::date>=a) then raise exception 'Leave overlaps existing request';end if;v:=v||'{"status":"pending"}';
 elsif p_kind in('expense','bank_entry') then
 if v->>'currency' is null or v->>'currency' not in('EUR','USD','GBP') or coalesce(v->>'amount_cents','') !~ '^-?[0-9]{1,14}$' or (v->>'amount_cents')::bigint=0 then raise exception 'Valid currency and nonzero amount required';end if;perform (v->>'date')::date;
 if p_kind='expense' then if (v->>'amount_cents')::bigint<0 or coalesce(length(v->>'receipt_reference'),0)=0 then raise exception 'Positive expense and receipt reference required';end if;v:=v||'{"status":"pending"}';
 elsif coalesce(length(v->>'account'),0)=0 or coalesce(length(v->>'reference'),0)=0 then raise exception 'Bank account label and unique reference required';end if;
 elsif p_kind='allocation' then
 -- Serialise all allocations for this owner's invoice set, then lock the bank row.
 perform 1 from public.admin_billing_workspaces where owner=auth.uid() for update;
 select * into bank from public.portal_operational_records where id=(v->>'bank_id')::uuid and kind='bank_entry' and created_by=auth.uid() and not archived for update;if not found then raise exception 'Own bank entry required';end if;
 select i into invoice from public.admin_billing_workspaces w cross join lateral jsonb_array_elements(w.data->'invoices')i where w.owner=auth.uid() and i->>'id'=v->>'invoice_id' and i->>'status' in('issued','paid');if not found then raise exception 'Issued invoice required';end if;
 if invoice->>'currency' is distinct from bank.data->>'currency' then raise exception 'Invoice and bank currency must match';end if;
 if coalesce(v->>'amount_cents','') !~ '^[0-9]{1,14}$' then raise exception 'Positive allocation required';end if;amount:=(v->>'amount_cents')::bigint;if amount<=0 then raise exception 'Positive allocation required';end if;
 select coalesce(sum((data->>'amount_cents')::bigint),0) into used from public.portal_operational_records where kind='allocation' and created_by=auth.uid() and not archived and data->>'bank_id'=bank.id::text;
 if (bank.data->>'amount_cents')::bigint<=0 or used+amount>(bank.data->>'amount_cents')::bigint then raise exception 'Allocation exceeds incoming bank amount';end if;
 select coalesce(sum((data->>'amount_cents')::bigint),0) into used from public.portal_operational_records where kind='allocation' and created_by=auth.uid() and not archived and data->>'invoice_id'=v->>'invoice_id';
 limit_cents:=(invoice->'snapshot'->>'total_cents')::bigint;if limit_cents is null or used+amount>limit_cents then raise exception 'Allocation exceeds invoice total';end if;
 v:=v||jsonb_build_object('currency',bank.data->>'currency','invoice_number',invoice->>'number');
 end if;
 if p_id is null then insert into public.portal_operational_records(kind,company_id,deal_id,employee_id,department,data,created_by,updated_by) values(p_kind,p_company,p_deal,p_employee,dept,v,auth.uid(),auth.uid()) returning * into saved;
 else update public.portal_operational_records set data=v,revision=revision+1,updated_by=auth.uid(),updated_at=now() where id=p_id returning * into saved;end if;
 insert into portal_private.operational_events(actor,record_id,event,revision) values(auth.uid(),saved.id,'saved_'||p_kind,saved.revision);return saved;
end;$$;
create function public.operational_transition(p_id uuid,p_revision integer,p_action text,p_reason text) returns void language plpgsql security definer set search_path='' as $$declare r public.portal_operational_records;status text;absence uuid;begin
 select * into r from public.portal_operational_records where id=p_id for update;if not found or r.revision is distinct from p_revision or r.archived or not portal_private.operational_allowed(r.kind,r.company_id,r.employee_id,r.department) then raise exception 'Record changed or not accessible';end if;
 if r.kind in('bank_entry','allocation') and r.created_by<>auth.uid() then raise exception 'Own financial record required';end if;
 if r.kind in('leave','expense') and p_action in('approve','reject') then
 if not portal_private.hr_manager() or r.created_by=auth.uid() or exists(select 1 from public.portal_hr_employees where id=r.employee_id and account_id=auth.uid()) then raise exception 'Independent HR approval required';end if;
 if r.data->>'status'<>'pending' or coalesce(length(trim(p_reason)),0)=0 then raise exception 'Pending request and decision reason required';end if;status:=case when p_action='approve' then 'approved' else 'rejected' end;
 if r.kind='leave' and p_action='approve' then absence:=public.hr_save_record(null,null,r.employee_id,'absence',jsonb_build_object('title','Approved leave','starts_at',((r.data->>'starts_on')::date::timestamp at time zone 'Europe/Amsterdam'),'ends_at',(((r.data->>'ends_on')::date+1)::timestamp at time zone 'Europe/Amsterdam')));end if;
 update public.portal_operational_records set data=data||jsonb_build_object('absence_record',absence,'status',status,'decision_reason',trim(p_reason),'decided_by',auth.uid(),'decided_at',now()),revision=revision+1,updated_by=auth.uid(),updated_at=now() where id=p_id;
 elsif r.kind in('leave','expense') and p_action='withdraw' and r.created_by=auth.uid() and r.data->>'status'='pending' then update public.portal_operational_records set data=data||'{"status":"withdrawn"}',revision=revision+1,updated_at=now(),updated_by=auth.uid() where id=p_id;
 elsif p_action='archive' and r.kind not in('leave','expense','bank_entry','commercial') and portal_private.is_admin() and coalesce(length(trim(p_reason)),0)>0 then update public.portal_operational_records set archived=true,revision=revision+1,updated_at=now(),updated_by=auth.uid() where id=p_id;
 else raise exception 'Transition not permitted';end if;
 insert into portal_private.operational_events(actor,record_id,event,revision,details) values(auth.uid(),p_id,p_action||'_'||r.kind,r.revision+1,jsonb_build_object('reason',trim(p_reason)));
end;$$;
revoke all on function public.operational_state(),public.hr_link_account(uuid,integer,uuid),public.operational_save(uuid,integer,text,uuid,uuid,uuid,jsonb),public.operational_transition(uuid,integer,text,text) from public,anon,service_role;
grant execute on function public.operational_state(),public.hr_link_account(uuid,integer,uuid),public.operational_save(uuid,integer,text,uuid,uuid,uuid,jsonb),public.operational_transition(uuid,integer,text,text) to authenticated;
create function public.hr_save_employee_account(p_id uuid,p_revision integer,p_data jsonb,p_account uuid) returns uuid language plpgsql security definer set search_path='' as $$declare rid uuid;rev integer;begin
 if not portal_private.hr_manager() then raise exception 'HR Management required';end if;
 rid:=public.hr_save_employee(p_id,p_revision,p_data);select revision into rev from public.portal_hr_employees where id=rid;perform public.hr_link_account(rid,rev,p_account);return rid;
end;$$;
create function public.hr_self_state() returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.is_active() or not portal_private.session_mfa_allowed() then raise exception 'Active employee with MFA required';end if;
 return jsonb_build_object('employees',coalesce((select jsonb_agg(jsonb_build_object('id',id,'name',name,'job_title',job_title,'start_date',start_date,'end_date',end_date,'weekly_minutes',weekly_minutes)) from public.portal_hr_employees where account_id=auth.uid() and not archived),'[]'::jsonb),
 'records',coalesce((select jsonb_agg(to_jsonb(r)) from public.portal_hr_records r join public.portal_hr_employees e on e.id=r.employee_id where e.account_id=auth.uid() and not e.archived and not r.archived),'[]'::jsonb),
 'documents',coalesce((select jsonb_agg(to_jsonb(d)) from public.portal_hr_documents d join public.portal_hr_employees e on e.id=d.employee_id where e.account_id=auth.uid() and not e.archived and not d.archived),'[]'::jsonb));end;$$;
create or replace function portal_private.hr_employee_path(p_path text) returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.is_active() and portal_private.session_mfa_allowed() and exists(select 1 from public.portal_hr_employees where id::text=split_part(p_path,'/',1) and not archived and (portal_private.hr_manager() or account_id=auth.uid()));$$;
create function portal_private.hr_own_document(p_path text) returns boolean language sql stable security definer set search_path='' as $$
 select portal_private.is_active() and portal_private.session_mfa_allowed() and exists(select 1 from public.portal_hr_documents d join public.portal_hr_employees e on e.id=d.employee_id where d.storage_path=p_path and not d.archived and not e.archived and e.account_id=auth.uid());$$;
revoke all on function portal_private.hr_own_document(text) from public,anon,service_role;grant execute on function portal_private.hr_own_document(text) to authenticated;
create policy hr_own_file_read on storage.objects for select to authenticated using(bucket_id='nexora-hr' and portal_private.hr_own_document(name));
create function public.hr_attach_receipt(p_employee uuid,p_data jsonb) returns uuid language plpgsql security definer set search_path='' as $$declare rid uuid;begin
 if not portal_private.is_active() or not portal_private.session_mfa_allowed() or not exists(select 1 from public.portal_hr_employees where id=p_employee and not archived and (account_id=auth.uid() or portal_private.hr_manager())) then raise exception 'Own employee file required';end if;
 if split_part(p_data->>'storage_path','/',1)<>p_employee::text or not exists(select 1 from storage.objects where bucket_id='nexora-hr' and name=p_data->>'storage_path' and (metadata->>'size')::integer=(p_data->>'byte_count')::integer and owner_id=auth.uid()::text) then raise exception 'Own uploaded receipt required';end if;
 insert into public.portal_hr_documents(employee_id,title,kind,storage_path,sha256,byte_count,created_by) values(p_employee,trim(p_data->>'title'),'other',p_data->>'storage_path',p_data->>'sha256',(p_data->>'byte_count')::integer,auth.uid()) returning id into rid;
 insert into portal_private.hr_events(actor,event,record_id) values(auth.uid(),'receipt_attached',rid);return rid;end;$$;
revoke all on function public.hr_save_employee_account(uuid,integer,jsonb,uuid),public.hr_self_state(),public.hr_attach_receipt(uuid,jsonb) from public,anon,service_role;
grant execute on function public.hr_save_employee_account(uuid,integer,jsonb,uuid),public.hr_self_state(),public.hr_attach_receipt(uuid,jsonb) to authenticated;
commit;
