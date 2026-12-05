begin;
create or replace function public.operational_state() returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.is_active() or not portal_private.session_mfa_allowed() then raise exception 'Active account with MFA required';end if;
 return jsonb_build_object('manager',portal_private.hr_manager(),'admin',portal_private.is_admin(),
 'records',coalesce((select jsonb_agg(to_jsonb(r) order by r.updated_at desc) from public.portal_operational_records r where portal_private.operational_allowed(r.kind,r.company_id,r.employee_id,r.department) and (r.kind not in('bank_entry','allocation') or r.created_by=auth.uid())),'[]'::jsonb),
 'employees',coalesce((select jsonb_agg(jsonb_build_object('id',e.id,'name',e.name,'account_id',e.account_id,'archived',e.archived)) from public.portal_hr_employees e where portal_private.hr_manager() or (e.account_id=auth.uid() and not e.archived)),'[]'::jsonb),
 'approvals',case when portal_private.is_admin() then coalesce((select jsonb_agg(x) from (select 'spa' as kind,id,transaction_code as reference from public.spa_agreements where status='awaiting_approval' union all select 'fco',id,transaction_code from public.fco_agreements where status='awaiting_approval' union all select 'jv',id,transaction_code from public.jv_agreements where status='awaiting_approval')x),'[]'::jsonb) else '[]'::jsonb end,
 'expenses',case when portal_private.is_admin() then coalesce((select jsonb_agg(jsonb_build_object('id',r.id,'title',r.data->>'title','employee',e.name,'currency',r.data->>'currency','amount_cents',r.data->>'amount_cents','date',r.data->>'date')) from public.portal_operational_records r join public.portal_hr_employees e on e.id=r.employee_id where r.kind='expense' and not r.archived and r.data->>'status'='approved'),'[]'::jsonb) else '[]'::jsonb end,
 'invoices',case when portal_private.is_admin() then coalesce((select jsonb_agg(jsonb_build_object('id',i->>'id','number',i->>'number','currency',i->>'currency','status',i->>'status','net_cents',i->'snapshot'->>'subtotal_cents','total_cents',i->'snapshot'->>'total_cents','due',i->'snapshot'->>'due_date')) from public.admin_billing_workspaces w cross join lateral jsonb_array_elements(w.data->'invoices')i where w.owner=auth.uid() and i->>'status' in('issued','paid')),'[]'::jsonb) else '[]'::jsonb end);
end;$$;
create function public.operational_allocate_expense(p_bank uuid,p_expense uuid,p_amount bigint,p_title text) returns uuid language plpgsql security definer set search_path='' as $$declare b public.portal_operational_records;e public.portal_operational_records;used bigint;rid uuid;begin
 if not portal_private.is_admin() or not portal_private.session_mfa_allowed() then raise exception 'Finance Management with MFA required';end if;
 -- Same lock order for every allocation: bank, then approved expense. No bank payment is executed.
 select * into b from public.portal_operational_records where id=p_bank and kind='bank_entry' and created_by=auth.uid() and not archived for update;
 if not found or (b.data->>'amount_cents')::bigint>=0 then raise exception 'Own outgoing bank entry required';end if;
 select * into e from public.portal_operational_records where id=p_expense and kind='expense' and not archived and data->>'status'='approved' for update;if not found then raise exception 'Approved expense required';end if;
 if b.data->>'currency' is distinct from e.data->>'currency' or p_amount is null or p_amount<=0 or coalesce(length(trim(p_title)),0) not between 1 and 200 then raise exception 'Matching currency, positive amount and reference required';end if;
 select coalesce(sum((data->>'amount_cents')::bigint),0) into used from public.portal_operational_records where kind='allocation' and not archived and data->>'bank_id'=p_bank::text;
 if used+p_amount>-(b.data->>'amount_cents')::bigint then raise exception 'Allocation exceeds bank debit';end if;
 select coalesce(sum((data->>'amount_cents')::bigint),0) into used from public.portal_operational_records where kind='allocation' and not archived and data->>'expense_id'=p_expense::text;
 if used+p_amount>(e.data->>'amount_cents')::bigint then raise exception 'Allocation exceeds expense';end if;
 insert into public.portal_operational_records(kind,department,data,created_by,updated_by) values('allocation','finance',jsonb_build_object('title',trim(p_title),'bank_id',p_bank,'expense_id',p_expense,'amount_cents',p_amount::text,'currency',b.data->>'currency','expense_title',e.data->>'title'),auth.uid(),auth.uid()) returning id into rid;
 insert into portal_private.operational_events(actor,record_id,event,revision) values(auth.uid(),rid,'expense_bank_allocated',1);return rid;
end;$$;
revoke all on function public.operational_allocate_expense(uuid,uuid,bigint,text) from public,anon,service_role;
grant execute on function public.operational_allocate_expense(uuid,uuid,bigint,text) to authenticated;
commit;
