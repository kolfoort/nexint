begin;
-- Append-only history for subsequent business-record changes. No backfill claims.
create table if not exists portal_private.hub_record_audit(
 id bigint generated always as identity primary key,
 area text not null,record_id uuid not null,actor uuid,
 operation text not null check(operation in('INSERT','UPDATE','DELETE')),
 before_data jsonb,after_data jsonb,created_at timestamptz not null default now()
);
alter table portal_private.hub_record_audit enable row level security;
revoke all on portal_private.hub_record_audit from public,anon,authenticated,service_role;
create index if not exists hub_record_audit_record on portal_private.hub_record_audit(area,record_id,id desc);
create or replace function portal_private.audit_hub_record() returns trigger
language plpgsql security definer set search_path='' as $$
declare previous jsonb;current_row jsonb;
begin
 if TG_OP<>'INSERT' then previous:=to_jsonb(OLD);end if;
 if TG_OP<>'DELETE' then current_row:=to_jsonb(NEW);end if;
 if TG_OP='UPDATE' and previous=current_row then return NEW;end if;
 insert into portal_private.hub_record_audit(area,record_id,actor,operation,before_data,after_data)
 values(TG_ARGV[0],coalesce(current_row->>'id',previous->>'id')::uuid,auth.uid(),TG_OP,previous,current_row);
 if TG_OP='DELETE' then return OLD;end if;return NEW;
end;$$;
revoke all on function portal_private.audit_hub_record() from public,anon,authenticated,service_role;
do $$declare rec record;begin
 for rec in select * from(values('portal_crm_items','crm'),('portal_hr_employees','hr_employee'),('portal_hr_records','hr_record'),('portal_hr_documents','hr_document'),('portal_finance_concepts','finance'),('portal_operational_records','operations'))v(table_name,area) loop
 if to_regclass('public.'||rec.table_name) is not null then
 execute format('drop trigger if exists hub_record_audit on public.%I',rec.table_name);
 execute format('create trigger hub_record_audit after insert or update or delete on public.%I for each row execute function portal_private.audit_hub_record(%L)',rec.table_name,rec.area);
 end if;
 end loop;
end;$$;
create or replace function public.hub_record_history(p_area text default null,p_record uuid default null) returns jsonb
language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.is_active() or not portal_private.is_admin() or not portal_private.session_mfa_allowed() then raise exception 'Administrator with MFA required';end if;
 if p_area is not null and p_area not in('crm','hr_employee','hr_record','hr_document','finance','operations') then raise exception 'Invalid area';end if;
 return coalesce((select jsonb_agg(to_jsonb(a) order by a.id desc) from(select * from portal_private.hub_record_audit where (p_area is null or area=p_area) and (p_record is null or record_id=p_record) order by id desc limit 100)a),'[]'::jsonb);
end;$$;
revoke all on function public.hub_record_history(text,uuid) from public,anon,authenticated,service_role;
grant execute on function public.hub_record_history(text,uuid) to authenticated;
commit;
