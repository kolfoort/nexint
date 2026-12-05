begin;
-- HR records are independent of portal accounts and client-billable hours.
create table public.portal_hr_employees(
 id uuid primary key default gen_random_uuid(),revision integer not null default 1,
 name text not null check(length(name) between 1 and 180),job_title text not null default '',email text not null default '',phone text not null default '',
 start_date date not null,end_date date,contract_type text not null check(contract_type in('permanent','fixed','freelance','on_call')),
 weekly_minutes integer not null default 0 check(weekly_minutes between 0 and 10080),rate_cents integer not null default 0 check(rate_cents between 0 and 10000000),
 currency text not null default 'EUR' check(currency in('EUR','USD','GBP')),archived boolean not null default false,
 created_at timestamptz not null default now(),updated_at timestamptz not null default now(),check(end_date is null or end_date>=start_date)
);
create table public.portal_hr_records(
 id uuid primary key default gen_random_uuid(),employee_id uuid not null references public.portal_hr_employees(id),kind text not null check(kind in('shift','absence','time','checklist')),
 revision integer not null default 1,data jsonb not null,starts_at timestamptz,ends_at timestamptz,
 minutes integer,rate_cents integer,currency text check(currency in('EUR','USD','GBP')),gross_cents bigint,
 status text not null default 'draft' check(status in('draft','approved','paid','cancelled','done')),
 archived boolean not null default false,created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create index hr_records_employee on public.portal_hr_records(employee_id,kind,starts_at);
create table public.portal_hr_documents(
 id uuid primary key default gen_random_uuid(),employee_id uuid not null references public.portal_hr_employees(id),
 title text not null check(length(title) between 1 and 180),kind text not null check(kind in('contract','addendum','certificate','other')),
 storage_path text not null unique,sha256 text not null check(sha256~'^[0-9a-f]{64}$'),byte_count integer not null check(byte_count>0 and byte_count<=20971520),
 expires_on date,previous_id uuid references public.portal_hr_documents(id),archived boolean not null default false,created_by uuid not null,created_at timestamptz not null default now()
);
create table portal_private.hr_events(id bigint generated always as identity primary key,actor uuid not null,event text not null,record_id uuid,created_at timestamptz not null default now());
alter table public.portal_hr_employees enable row level security;alter table public.portal_hr_records enable row level security;alter table public.portal_hr_documents enable row level security;alter table portal_private.hr_events enable row level security;
revoke all on public.portal_hr_employees,public.portal_hr_records,public.portal_hr_documents,portal_private.hr_events from public,anon,authenticated,service_role;
create function portal_private.hr_manager() returns boolean language sql stable security definer set search_path='' as $$select portal_private.is_active() and portal_private.is_admin() and portal_private.session_mfa_allowed()$$;
revoke all on function portal_private.hr_manager() from public,anon,service_role;grant execute on function portal_private.hr_manager() to authenticated;
create function public.hr_state() returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.hr_manager() then raise exception 'HR Management with MFA required';end if;
 return jsonb_build_object('employees',coalesce((select jsonb_agg(to_jsonb(e) order by e.name) from public.portal_hr_employees e),'[]'::jsonb),
 'records',coalesce((select jsonb_agg(to_jsonb(r) order by r.starts_at desc nulls last,r.created_at desc) from public.portal_hr_records r),'[]'::jsonb),
 'documents',coalesce((select jsonb_agg(to_jsonb(d) order by d.created_at desc) from public.portal_hr_documents d),'[]'::jsonb),
 'events',coalesce((select jsonb_agg(to_jsonb(e)) from(select * from portal_private.hr_events order by id desc limit 100)e),'[]'::jsonb));end;$$;
create function public.hr_save_employee(p_id uuid,p_revision integer,p_data jsonb) returns uuid language plpgsql security definer set search_path='' as $$declare e public.portal_hr_employees;rid uuid;begin
 if not portal_private.hr_manager() then raise exception 'HR Management with MFA required';end if;
 if jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>5000 then raise exception 'Invalid employee';end if;
 if p_id is not null then select * into e from public.portal_hr_employees where id=p_id for update;if not found or e.revision is distinct from p_revision then raise exception 'Employee changed; refresh';end if;end if;
 if length(coalesce(p_data->>'job_title',''))>180 or length(coalesce(p_data->>'email',''))>254 or length(coalesce(p_data->>'phone',''))>80 then raise exception 'Employee fields too long';end if;
 if coalesce(p_data->>'email','')<>'' and p_data->>'email' !~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$' then raise exception 'Invalid email';end if;
 if p_id is null then insert into public.portal_hr_employees(name,job_title,email,phone,start_date,end_date,contract_type,weekly_minutes,rate_cents,currency) values(trim(p_data->>'name'),coalesce(p_data->>'job_title',''),coalesce(p_data->>'email',''),coalesce(p_data->>'phone',''),(p_data->>'start_date')::date,nullif(p_data->>'end_date','')::date,p_data->>'contract_type',(p_data->>'weekly_minutes')::integer,(p_data->>'rate_cents')::integer,p_data->>'currency') returning id into rid;
 else update public.portal_hr_employees set name=trim(p_data->>'name'),job_title=coalesce(p_data->>'job_title',''),email=coalesce(p_data->>'email',''),phone=coalesce(p_data->>'phone',''),start_date=(p_data->>'start_date')::date,end_date=nullif(p_data->>'end_date','')::date,contract_type=p_data->>'contract_type',weekly_minutes=(p_data->>'weekly_minutes')::integer,rate_cents=(p_data->>'rate_cents')::integer,currency=p_data->>'currency',revision=revision+1,updated_at=now() where id=p_id returning id into rid;end if;
 if p_id is null then insert into public.portal_hr_records(employee_id,kind,data) values(rid,'checklist',jsonb_build_object('title','Contract and personnel documents','due',p_data->>'start_date')),(rid,'checklist',jsonb_build_object('title','Onboarding and access review','due',p_data->>'start_date'));end if;
 insert into portal_private.hr_events(actor,event,record_id) values(auth.uid(),'employee_saved',rid);return rid;end;$$;
create function public.hr_save_record(p_id uuid,p_revision integer,p_employee uuid,p_kind text,p_data jsonb) returns uuid language plpgsql security definer set search_path='' as $$
declare e public.portal_hr_employees;r public.portal_hr_records;rid uuid;a timestamptz;b timestamptz;mins integer;pause integer;rate integer;cur text;begin
 if not portal_private.hr_manager() then raise exception 'HR Management with MFA required';end if;
 if jsonb_typeof(p_data) is distinct from 'object' or octet_length(p_data::text)>6000 or length(coalesce(p_data->>'title','')) not between 1 and 500 then raise exception 'Valid title required';end if;
 -- Employee lock serializes overlapping schedule checks and rate snapshots.
 select * into e from public.portal_hr_employees where id=p_employee for update;if not found or e.archived then raise exception 'Active employee required';end if;
 if p_kind not in('shift','absence','time','checklist') or p_kind is null then raise exception 'Invalid record kind';end if;
 if p_id is not null then select * into r from public.portal_hr_records where id=p_id for update;if not found or r.employee_id<>p_employee or r.kind<>p_kind or r.revision is distinct from p_revision or r.status<>'draft' or r.archived then raise exception 'Current draft required';end if;end if;
 if p_kind in('shift','absence','time') then a:=(p_data->>'starts_at')::timestamptz;b:=(p_data->>'ends_at')::timestamptz;if a is null or b is null or b<=a or (p_kind<>'absence' and b-a>interval '24 hours') or b-a>interval '366 days' then raise exception 'Invalid time interval';end if;end if;
 if p_kind in('shift','absence') and exists(select 1 from public.portal_hr_records x where x.employee_id=p_employee and x.kind in('shift','absence') and x.status<>'cancelled' and not x.archived and x.id is distinct from p_id and x.starts_at<b and x.ends_at>a) then raise exception 'Schedule overlaps existing shift or absence';end if;
 if p_kind='time' then
 if exists(select 1 from public.portal_hr_records x where x.employee_id=p_employee and x.kind='time' and x.status<>'cancelled' and not x.archived and x.id is distinct from p_id and x.starts_at<b and x.ends_at>a) then raise exception 'Worked time overlaps';end if;
 pause:=(p_data->>'break_minutes')::integer;if pause is null or pause<0 then raise exception 'Invalid break';end if;mins:=floor(extract(epoch from(b-a))/60)::integer-pause;if mins<=0 then raise exception 'Working time must be positive';end if;rate:=e.rate_cents;cur:=e.currency;
 end if;
 if p_kind='checklist' then perform nullif(p_data->>'due','')::date;end if;
 if p_id is null then insert into public.portal_hr_records(employee_id,kind,data,starts_at,ends_at,minutes,rate_cents,currency,gross_cents) values(p_employee,p_kind,jsonb_build_object('title',p_data->>'title','break_minutes',pause,'due',nullif(p_data->>'due','')::date),a,b,mins,rate,cur,case when mins is not null then floor((mins::bigint*rate+30)/60) end) returning id into rid;
 else update public.portal_hr_records set data=jsonb_build_object('title',p_data->>'title','break_minutes',pause,'due',nullif(p_data->>'due','')::date),starts_at=a,ends_at=b,minutes=mins,rate_cents=rate,currency=cur,gross_cents=case when mins is not null then floor((mins::bigint*rate+30)/60) end,revision=revision+1,updated_at=now() where id=p_id returning id into rid;end if;
 insert into portal_private.hr_events(actor,event,record_id) values(auth.uid(),'record_saved_'||p_kind,rid);return rid;end;$$;
create function public.hr_transition(p_type text,p_id uuid,p_revision integer,p_action text) returns void language plpgsql security definer set search_path='' as $$declare r public.portal_hr_records;e public.portal_hr_employees;begin
 if not portal_private.hr_manager() then raise exception 'HR Management with MFA required';end if;
 if p_type='employee' and p_action in('archive','restore') then select * into e from public.portal_hr_employees where id=p_id for update;if not found or e.revision is distinct from p_revision then raise exception 'Employee changed';end if;
 if p_action='archive' and exists(select 1 from public.portal_hr_records where employee_id=p_id and kind in('shift','absence') and not archived and status='draft' and ends_at>now()) then raise exception 'Cancel future schedule first';end if;
 update public.portal_hr_employees set archived=p_action='archive',revision=revision+1,updated_at=now() where id=p_id;
 elsif p_type='record' then select * into r from public.portal_hr_records where id=p_id for update;if not found or r.revision is distinct from p_revision then raise exception 'Record changed';end if;
 if p_action='approve' and r.kind='time' and r.status='draft' then update public.portal_hr_records set status='approved',revision=revision+1,updated_at=now() where id=p_id;
 elsif p_action='paid' and r.kind='time' and r.status='approved' then update public.portal_hr_records set status='paid',revision=revision+1,updated_at=now() where id=p_id;
 elsif p_action='reopen' and r.kind='time' and r.status='approved' then update public.portal_hr_records set status='draft',revision=revision+1,updated_at=now() where id=p_id;
 elsif p_action='done' and r.kind='checklist' and r.status='draft' then update public.portal_hr_records set status='done',revision=revision+1,updated_at=now() where id=p_id;
 elsif p_action='cancel' and r.status='draft' then update public.portal_hr_records set status='cancelled',revision=revision+1,updated_at=now() where id=p_id;
 else raise exception 'Transition not allowed';end if;
 else raise exception 'Action not allowed';end if;
 insert into portal_private.hr_events(actor,event,record_id) values(auth.uid(),p_type||'_'||p_action,p_id);end;$$;
create function public.hr_attach_document(p_employee uuid,p_data jsonb) returns uuid language plpgsql security definer set search_path='' as $$declare rid uuid;previous uuid;begin
 if not portal_private.hr_manager() then raise exception 'HR Management with MFA required';end if;
 if not exists(select 1 from public.portal_hr_employees where id=p_employee and not archived) then raise exception 'Active employee required';end if;
 if split_part(p_data->>'storage_path','/',1)<>p_employee::text or not exists(select 1 from storage.objects where bucket_id='nexora-hr' and name=p_data->>'storage_path' and (metadata->>'size')::integer=(p_data->>'byte_count')::integer) then raise exception 'Uploaded HR file required';end if;
 previous:=nullif(p_data->>'previous_id','')::uuid;if previous is not null and not exists(select 1 from public.portal_hr_documents where id=previous and employee_id=p_employee and not archived) then raise exception 'Previous document must belong to employee';end if;
 insert into public.portal_hr_documents(employee_id,title,kind,storage_path,sha256,byte_count,expires_on,previous_id,created_by) values(p_employee,trim(p_data->>'title'),p_data->>'kind',p_data->>'storage_path',p_data->>'sha256',(p_data->>'byte_count')::integer,nullif(p_data->>'expires_on','')::date,previous,auth.uid()) returning id into rid;
 insert into portal_private.hr_events(actor,event,record_id) values(auth.uid(),'document_attached',rid);return rid;end;$$;
revoke all on function public.hr_state(),public.hr_save_employee(uuid,integer,jsonb),public.hr_save_record(uuid,integer,uuid,text,jsonb),public.hr_transition(text,uuid,integer,text),public.hr_attach_document(uuid,jsonb) from public,anon,service_role;
grant execute on function public.hr_state(),public.hr_save_employee(uuid,integer,jsonb),public.hr_save_record(uuid,integer,uuid,text,jsonb),public.hr_transition(text,uuid,integer,text),public.hr_attach_document(uuid,jsonb) to authenticated;
insert into storage.buckets(id,name,public,file_size_limit,allowed_mime_types) values('nexora-hr','nexora-hr',false,20971520,array['application/pdf','image/jpeg','image/png']) on conflict(id) do nothing;
create function portal_private.hr_employee_path(p_path text) returns boolean language sql stable security definer set search_path='' as $$select portal_private.hr_manager() and exists(select 1 from public.portal_hr_employees where id::text=split_part(p_path,'/',1) and not archived)$$;
revoke all on function portal_private.hr_employee_path(text) from public,anon,service_role;grant execute on function portal_private.hr_employee_path(text) to authenticated;
create policy hr_file_insert on storage.objects for insert to authenticated with check(bucket_id='nexora-hr' and portal_private.hr_employee_path(name));
create policy hr_file_read on storage.objects for select to authenticated using(bucket_id='nexora-hr' and portal_private.hr_manager());
-- Immutable objects: no authenticated update/delete policy. Expiring URLs are generated on demand.
commit;
