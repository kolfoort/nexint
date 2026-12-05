begin;
-- Independent sandbox records; no mutation of existing contracts, members or funds.
create table public.portal_escrow_sandbox(
 id uuid primary key default gen_random_uuid(),
 created_by uuid not null references public.portal_members(user_id),
 recipient uuid not null references public.portal_members(user_id),
 reference text not null check(length(reference) between 1 and 120),
 description text not null check(length(description) between 1 and 2000),
 currency text not null check(currency in ('eur','usd','gbp','aud','cad')),
 amount numeric(16,2) not null check(amount>0 and amount<=10000000),
 inspection_seconds integer not null check(inspection_seconds between 86400 and 2592000),
 buyer_email text not null check(buyer_email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'),
 seller_email text not null check(seller_email ~ '^[^[:space:]@]+@[^[:space:]@]+\.[^[:space:]@]+$'),
 state text not null default 'draft' check(state in ('draft','submitting','submitted','uncertain')),
 revision integer not null default 1,
 provider_id bigint unique,
 provider_snapshot jsonb,
 provider_checked_at timestamptz,
 shared_at timestamptz,
 attempt_id uuid,
 created_at timestamptz not null default now(),
 updated_at timestamptz not null default now(),
 check(buyer_email<>seller_email)
);
alter table public.portal_escrow_sandbox enable row level security;
revoke all on public.portal_escrow_sandbox from public,anon,authenticated;
grant select on public.portal_escrow_sandbox to authenticated;
grant select,update on public.portal_escrow_sandbox to service_role;
create policy escrow_sandbox_read on public.portal_escrow_sandbox for select to authenticated using(
 (select portal_private.session_mfa_allowed()) and
 ((select portal_private.is_admin()) or ((select portal_private.is_active()) and recipient=(select auth.uid()) and shared_at is not null))
);
create table public.portal_escrow_sandbox_events(
 id bigint generated always as identity primary key,
 escrow_id uuid not null references public.portal_escrow_sandbox(id),
 actor uuid,
 event text not null,
 at timestamptz not null default now()
);
alter table public.portal_escrow_sandbox_events enable row level security;
revoke all on public.portal_escrow_sandbox_events from public,anon,authenticated;
grant select on public.portal_escrow_sandbox_events to authenticated;
grant insert on public.portal_escrow_sandbox_events to service_role;
grant usage,select on sequence public.portal_escrow_sandbox_events_id_seq to service_role;
create policy escrow_event_read on public.portal_escrow_sandbox_events for select to authenticated using(
 (select portal_private.session_mfa_allowed()) and exists(select 1 from public.portal_escrow_sandbox e where e.id=escrow_id)
);
create function public.save_escrow_sandbox(p_id uuid,p_revision integer,p_data jsonb) returns public.portal_escrow_sandbox language plpgsql security definer set search_path='' as $$
declare e public.portal_escrow_sandbox;r uuid;
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Administrator with MFA required';end if;
 if length(p_data::text)>5000 then raise exception 'Request too large';end if;
 r:=(p_data->>'recipient')::uuid;
 if not exists(select 1 from public.portal_members where user_id=r and active and not is_admin) then raise exception 'Select an active external account';end if;
 if not exists(select 1 from public.portal_members where user_id=r and lower(email)=lower(trim(p_data->>'buyer_email'))) then raise exception 'Buyer must match assigned account';end if;
 if p_id is not null then
  select * into e from public.portal_escrow_sandbox where id=p_id for update;
  if not found or e.state<>'draft' or e.revision<>p_revision then raise exception 'Only current private drafts can be edited';end if;
  update public.portal_escrow_sandbox set recipient=r,reference=trim(p_data->>'reference'),description=trim(p_data->>'description'),currency=lower(p_data->>'currency'),amount=(p_data->>'amount')::numeric,inspection_seconds=(p_data->>'inspection_seconds')::integer,buyer_email=lower(trim(p_data->>'buyer_email')),seller_email=lower(trim(p_data->>'seller_email')),revision=revision+1,shared_at=null,updated_at=now() where id=p_id returning * into e;
 else
  insert into public.portal_escrow_sandbox(created_by,recipient,reference,description,currency,amount,inspection_seconds,buyer_email,seller_email) values(auth.uid(),r,trim(p_data->>'reference'),trim(p_data->>'description'),lower(p_data->>'currency'),(p_data->>'amount')::numeric,(p_data->>'inspection_seconds')::integer,lower(trim(p_data->>'buyer_email')),lower(trim(p_data->>'seller_email'))) returning * into e;
 end if;
 insert into public.portal_escrow_sandbox_events(escrow_id,actor,event) values(e.id,auth.uid(),'sandbox_draft_saved');return e;
end;$$;
create function public.share_escrow_sandbox(p_id uuid,p_revision integer) returns void language plpgsql security definer set search_path='' as $$
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Administrator with MFA required';end if;
 update public.portal_escrow_sandbox set shared_at=now(),updated_at=now() where id=p_id and revision=p_revision and state in ('draft','submitted');
 if not found then raise exception 'Refresh the sandbox record';end if;
 insert into public.portal_escrow_sandbox_events(escrow_id,actor,event) values(p_id,auth.uid(),'sandbox_shared');
end;$$;
create function public.claim_escrow_sandbox(p_id uuid,p_revision integer) returns public.portal_escrow_sandbox language plpgsql security definer set search_path='' as $$
declare e public.portal_escrow_sandbox;
begin
 if not portal_private.session_mfa_allowed() or not portal_private.is_admin() then raise exception 'Administrator with MFA required';end if;
 update public.portal_escrow_sandbox set state='submitting',attempt_id=gen_random_uuid(),updated_at=now() where id=p_id and state='draft' and revision=p_revision returning * into e;
 if not found then raise exception 'Already submitted or changed. Reconcile before retrying.';end if;
 insert into public.portal_escrow_sandbox_events(escrow_id,actor,event) values(e.id,auth.uid(),'sandbox_provider_request_claimed');return e;
end;$$;
-- Only the server can reconcile a claimed request. No automatic retry of POST.
create function public.complete_escrow_sandbox(p_id uuid,p_attempt uuid,p_provider_id bigint,p_snapshot jsonb) returns void language plpgsql security definer set search_path='' as $$
begin
 if auth.role() is distinct from 'service_role' then raise exception 'Server required';end if;
 if p_provider_id is not null and (p_provider_id<=0 or (p_snapshot->>'id')::bigint is distinct from p_provider_id) then raise exception 'Provider mismatch';end if;
 update public.portal_escrow_sandbox set state=case when p_provider_id is null then 'uncertain' else 'submitted' end,provider_id=p_provider_id,provider_snapshot=p_snapshot,provider_checked_at=case when p_provider_id is not null then now() end,updated_at=now() where id=p_id and attempt_id=p_attempt and state='submitting';
 if not found then raise exception 'Request no longer pending';end if;
 insert into public.portal_escrow_sandbox_events(escrow_id,event) values(p_id,case when p_provider_id is null then 'sandbox_provider_result_uncertain' else 'sandbox_provider_recorded' end);
end;$$;
revoke all on function public.save_escrow_sandbox(uuid,integer,jsonb),public.share_escrow_sandbox(uuid,integer),public.claim_escrow_sandbox(uuid,integer) from public,anon,service_role;
grant execute on function public.save_escrow_sandbox(uuid,integer,jsonb),public.share_escrow_sandbox(uuid,integer),public.claim_escrow_sandbox(uuid,integer) to authenticated;
revoke all on function public.complete_escrow_sandbox(uuid,uuid,bigint,jsonb) from public,anon,authenticated;
grant execute on function public.complete_escrow_sandbox(uuid,uuid,bigint,jsonb) to service_role;
commit;
