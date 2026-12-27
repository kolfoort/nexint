-- Rate-limit metadata only. Message bodies and raw IP addresses are not stored.
create table if not exists public.public_enquiry_limits (
 key text primary key check (key ~ '^[0-9a-f]{64}$'),
 window_start timestamptz not null default now(),
 attempts integer not null default 1 check (attempts > 0)
);
alter table public.public_enquiry_limits enable row level security;
revoke all on public.public_enquiry_limits from public, anon, authenticated;
create or replace function public.claim_public_enquiry_slot(p_key text)
returns boolean language plpgsql security definer set search_path = '' as $$
declare current_attempts integer;
begin
 if p_key !~ '^[0-9a-f]{64}$' then return false; end if;
 -- A primary-key UPSERT serializes concurrent requests for the same key.
 insert into public.public_enquiry_limits as limits (key,window_start,attempts)
 values (p_key,now(),1)
 on conflict (key) do update set
 attempts=case when limits.window_start<now()-interval '15 minutes' then 1 else least(limits.attempts+1,100000) end,
 window_start=case when limits.window_start<now()-interval '15 minutes' then now() else limits.window_start end
 returning attempts into current_attempts;
 return current_attempts<=5;
end;
$$;
revoke all on function public.claim_public_enquiry_slot(text) from public,anon,authenticated;
grant execute on function public.claim_public_enquiry_slot(text) to service_role;