begin;
-- Concept planning only: no invoice numbering, fiscal journal or payment execution.
create table public.portal_finance_concepts(
 id uuid primary key default gen_random_uuid(),recipient uuid not null references public.portal_members(user_id),
 kind text not null check(kind in ('sale','purchase','commission','payment')),
 revision integer not null default 1,archived boolean not null default false,
 data jsonb not null,net numeric(20,2) not null,tax numeric(20,2) not null,total numeric(20,2) not null,
 created_by uuid not null default auth.uid(),updated_by uuid not null default auth.uid(),
 created_at timestamptz not null default now(),updated_at timestamptz not null default now()
);
create table portal_private.finance_concept_events(id bigint generated always as identity primary key,concept_id uuid not null references public.portal_finance_concepts(id),actor uuid not null,event text not null,revision integer not null,snapshot jsonb not null,created_at timestamptz not null default now());
alter table public.portal_finance_concepts enable row level security;
alter table portal_private.finance_concept_events enable row level security;
revoke all on public.portal_finance_concepts,portal_private.finance_concept_events from public,anon,authenticated,service_role;
create function portal_private.finance_concept_allowed(p_client uuid) returns boolean language sql stable security definer set search_path='' as $$select portal_private.session_mfa_allowed() and portal_private.is_active() and portal_private.staff_client_allowed(p_client,'finance')$$;
revoke all on function portal_private.finance_concept_allowed(uuid) from public,anon,service_role;
grant execute on function portal_private.finance_concept_allowed(uuid) to authenticated;
grant select on public.portal_finance_concepts to authenticated;
create policy finance_concept_read on public.portal_finance_concepts for select to authenticated using(portal_private.finance_concept_allowed(recipient));
create function public.save_finance_concept(p_id uuid,p_revision integer,p_data jsonb) returns public.portal_finance_concepts language plpgsql security definer set search_path='' as $$
declare old public.portal_finance_concepts; saved public.portal_finance_concepts; client uuid; k text; item jsonb; q numeric; price numeric; subtotal numeric:=0; taxvalue numeric:=0; rate numeric; normalized jsonb:='[]'; src uuid;
begin
 client:=(p_data->>'recipient')::uuid;k:=p_data->>'kind';
 if not portal_private.finance_concept_allowed(client) or not exists(select 1 from public.portal_members where user_id=client and not is_admin and not is_staff) then raise exception 'Assigned Finance client with MFA required';end if;
 if p_id is not null then select * into old from public.portal_finance_concepts where id=p_id for update;if not found or old.revision is distinct from p_revision or old.archived or not portal_private.finance_concept_allowed(old.recipient) or old.recipient<>client or old.kind<>k then raise exception 'Concept changed or not accessible; refresh';end if;end if;
 if k is null or k not in ('sale','purchase','commission','payment') or coalesce(p_data->>'currency','') not in ('EUR','USD','GBP') or coalesce(length(trim(p_data->>'reference')),0) not between 1 and 120 or coalesce(length(trim(p_data->>'counterparty')),0) not between 1 and 180 then raise exception 'Select kind, currency, reference and counterparty';end if;
 if coalesce(p_data->>'date','') !~ '^\d{4}-\d{2}-\d{2}$' or coalesce(p_data->>'due','') !~ '^\d{4}-\d{2}-\d{2}$' or (p_data->>'due')::date<(p_data->>'date')::date then raise exception 'Valid date and due date required';end if;
 if coalesce(length(p_data->>'notes'),0)>2000 then raise exception 'Notes too long';end if;
 src:=nullif(p_data->>'source_id','')::uuid;if src is not null and not exists(select 1 from public.portal_quote_requests where id=src and recipient=client) then raise exception 'Transaction must belong to selected client';end if;
 if coalesce(p_data->>'tax_mode','') not in ('rate','zero','reverse','exempt') then raise exception 'Select explicit tax treatment';end if;
 rate:=case when p_data->>'tax_mode'='rate' then (p_data->>'tax_rate')::numeric else 0 end;
 if rate is null or rate<0 or rate>100 or scale(rate)>4 or (p_data->>'tax_mode'<>'rate' and coalesce(length(trim(p_data->>'tax_note')),0)<3) then raise exception 'Valid tax rate or treatment note required';end if;
 if k in ('commission','payment') and coalesce(p_data->>'direction','') not in ('incoming','outgoing') then raise exception 'Select incoming or outgoing';end if;
 if k='payment' and (rate<>0 or p_data->>'tax_mode'<>'zero') then raise exception 'Payment planning has no tax';end if;
 if jsonb_typeof(p_data->'lines') is distinct from 'array' or jsonb_array_length(p_data->'lines') not between 1 and 50 then raise exception 'Add 1 to 50 lines';end if;
 for item in select value from jsonb_array_elements(p_data->'lines') loop
 if coalesce(item->>'quantity','') !~ '^\d+(\.\d{1,6})?$' or coalesce(item->>'rate','') !~ '^\d+(\.\d{1,4})?$' then raise exception 'Use positive quantities and prices with 6/4 decimals';end if;
 q:=(item->>'quantity')::numeric;price:=(item->>'rate')::numeric;
 if q<=0 or price<0 or q>1000000000 or price>1000000000 or coalesce(length(trim(item->>'description')),0) not between 1 and 500 or coalesce(length(trim(item->>'unit')),0) not between 1 and 20 then raise exception 'Invalid line';end if;
 subtotal:=subtotal+round(q*price,2);normalized:=normalized||jsonb_build_array(jsonb_build_object('description',trim(item->>'description'),'quantity',q::text,'rate',price::text,'unit',trim(item->>'unit'),'net',round(q*price,2)));
 end loop;
 if subtotal<=0 or subtotal>1000000000000 then raise exception 'Concept amount outside supported range';end if;
 taxvalue:=round(subtotal*rate/100,2);
 -- Allowlisted snapshot only; callers cannot inject issued/paid status or official numbers.
 p_data:=jsonb_build_object('direction',case when k='sale' then 'incoming' when k='purchase' then 'outgoing' else p_data->>'direction' end,'reference',trim(p_data->>'reference'),'counterparty',trim(p_data->>'counterparty'),'date',(p_data->>'date')::date,'due',(p_data->>'due')::date,'currency',p_data->>'currency','tax_mode',p_data->>'tax_mode','tax_rate',rate,'tax_note',left(coalesce(p_data->>'tax_note',''),500),'notes',coalesce(p_data->>'notes',''),'source_id',src,'lines',normalized);
 if p_id is null then insert into public.portal_finance_concepts(recipient,kind,data,net,tax,total) values(client,k,p_data,subtotal,taxvalue,subtotal+taxvalue) returning * into saved;
 else update public.portal_finance_concepts set data=p_data,net=subtotal,tax=taxvalue,total=subtotal+taxvalue,revision=revision+1,updated_by=auth.uid(),updated_at=now() where id=p_id returning * into saved;end if;
 insert into portal_private.finance_concept_events(concept_id,actor,event,revision,snapshot) values(saved.id,auth.uid(),'concept_saved',saved.revision,to_jsonb(saved));return saved;
end;$$;
create function public.archive_finance_concept(p_id uuid,p_revision integer,p_archived boolean) returns void language plpgsql security definer set search_path='' as $$
declare old public.portal_finance_concepts;
begin
 select * into old from public.portal_finance_concepts where id=p_id for update;
 if not found or not portal_private.finance_concept_allowed(old.recipient) or old.revision is distinct from p_revision or p_archived is null then raise exception 'Assigned Finance access and current revision required';end if;
 update public.portal_finance_concepts set archived=p_archived,revision=revision+1,updated_at=now(),updated_by=auth.uid() where id=p_id;
 insert into portal_private.finance_concept_events(concept_id,actor,event,revision,snapshot) values(p_id,auth.uid(),case when p_archived then 'concept_archived' else 'concept_restored' end,old.revision+1,to_jsonb(old));
end;$$;
revoke all on function public.save_finance_concept(uuid,integer,jsonb),public.archive_finance_concept(uuid,integer,boolean) from public,anon,service_role;
grant execute on function public.save_finance_concept(uuid,integer,jsonb),public.archive_finance_concept(uuid,integer,boolean) to authenticated;
commit;
