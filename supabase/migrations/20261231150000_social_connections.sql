begin;
create table portal_private.social_oauth_states(
 state_hash text primary key check(state_hash ~ '^[a-f0-9]{64}$'),
 user_id uuid not null references public.portal_members(user_id),expires_at timestamptz not null default now()+interval '10 minutes'
);
create table portal_private.social_connections(
 channel text primary key check(channel='instagram'),account_id text not null check(account_id='17841467506447918'),
 username text not null check(username='nexora_int'),business_id text not null check(business_id='1191982923444974'),
 secret_id uuid not null,expires_at timestamptz not null,connected_by uuid not null references public.portal_members(user_id),updated_at timestamptz not null default now()
);
alter table portal_private.social_oauth_states enable row level security;
alter table portal_private.social_connections enable row level security;
revoke all on portal_private.social_oauth_states,portal_private.social_connections from public,anon,authenticated,service_role;
create function public.social_oauth_begin(p_hash text) returns void language plpgsql security definer set search_path='' as $$begin
 if not portal_private.social_allowed() then raise exception 'Management access required';end if;
 delete from portal_private.social_oauth_states where expires_at<now() or user_id=auth.uid();
 insert into portal_private.social_oauth_states(state_hash,user_id) values(p_hash,auth.uid());
end;$$;
create function public.social_oauth_consume(p_hash text) returns uuid language plpgsql security definer set search_path='' as $$declare actor uuid;begin
 delete from portal_private.social_oauth_states where state_hash=p_hash and expires_at>now() returning user_id into actor;
 if actor is null or not exists(select 1 from public.portal_members where user_id=actor and active and is_admin) then raise exception 'Invalid connection request';end if;
 return actor;
end;$$;
create function public.social_connection_status() returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.social_allowed() then raise exception 'Management access required';end if;
 return (select jsonb_build_object('channel',channel,'accountId',account_id,'username',username,'expiresAt',expires_at,'configured',expires_at>now()+interval '5 minutes') from portal_private.social_connections where channel='instagram');
end;$$;
create function public.social_connection_store(p_token text,p_expiry timestamptz,p_actor uuid) returns void language plpgsql security definer set search_path='' as $$declare sid uuid;begin
 if p_token is null or length(p_token)<20 or p_expiry<=now() or p_expiry>now()+interval '61 days' or not exists(select 1 from public.portal_members where user_id=p_actor and active and is_admin) then raise exception 'Invalid connection';end if;
 perform pg_advisory_xact_lock(1479979,337455291);
 select secret_id into sid from portal_private.social_connections where channel='instagram';
 if sid is null then sid:=vault.create_secret(p_token,'nexora_instagram_publishing');else perform vault.update_secret(sid,p_token);end if;
 insert into portal_private.social_connections(channel,account_id,username,business_id,secret_id,expires_at,connected_by)
 values('instagram','17841467506447918','nexora_int','1191982923444974',sid,p_expiry,p_actor)
 on conflict(channel) do update set expires_at=excluded.expires_at,connected_by=excluded.connected_by,updated_at=now();
end;$$;
create function public.social_connection_token() returns text language sql stable security definer set search_path='' as $$
 select v.decrypted_secret from portal_private.social_connections c join vault.decrypted_secrets v on v.id=c.secret_id where c.channel='instagram' and c.expires_at>now()+interval '5 minutes'
$$;
revoke all on function public.social_oauth_begin(text),public.social_oauth_consume(text),public.social_connection_status(),public.social_connection_store(text,timestamptz,uuid),public.social_connection_token() from public,anon,authenticated,service_role;
grant execute on function public.social_oauth_begin(text),public.social_connection_status() to authenticated;
grant execute on function public.social_oauth_consume(text),public.social_connection_store(text,timestamptz,uuid),public.social_connection_token() to service_role;
commit;
