begin;
create table portal_private.hub_push_config(id boolean primary key default true check(id), worker_token uuid not null default gen_random_uuid(), vapid jsonb);
insert into portal_private.hub_push_config(id) values(true);
create table portal_private.hub_push_devices(id uuid primary key default gen_random_uuid(),user_id uuid not null references public.portal_members(user_id),endpoint text not null unique,keys jsonb not null,origin text not null check(origin in('https://nexint.eu','https://hub.nexint.eu')),language text not null default 'en',created_at timestamptz not null default now(),updated_at timestamptz not null default now());
create table portal_private.hub_notifications(id uuid primary key default gen_random_uuid(),user_id uuid not null references public.portal_members(user_id),kind text not null,source_id uuid not null,mailbox text,created_at timestamptz not null default now(),read_at timestamptz,unique(user_id,kind,source_id));
create index hub_notifications_user on portal_private.hub_notifications(user_id,created_at desc);
create table portal_private.hub_push_queue(id uuid primary key default gen_random_uuid(),device_id uuid not null references portal_private.hub_push_devices(id) on delete cascade,event_id uuid not null references portal_private.hub_notifications(id),attempts integer not null default 0,next_at timestamptz not null default now(),lease uuid,leased_at timestamptz,sent_at timestamptz,last_status integer,unique(device_id,event_id));
alter table portal_private.hub_push_config enable row level security;
alter table portal_private.hub_push_devices enable row level security;
alter table portal_private.hub_notifications enable row level security;
alter table portal_private.hub_push_queue enable row level security;
revoke all on portal_private.hub_push_config,portal_private.hub_push_devices,portal_private.hub_notifications,portal_private.hub_push_queue from public,anon,authenticated,service_role;

create function portal_private.hub_event_allowed(n portal_private.hub_notifications) returns boolean language sql stable security definer set search_path='' as $$
select exists(select 1 from public.portal_members m where m.user_id=n.user_id and m.active and case
 when n.kind='mail' then exists(select 1 from public.portal_inbox_messages im join public.portal_inbox_mailboxes b on b.address=im.mailbox where im.id=n.source_id and ((m.is_admin and b.owner_user_id=m.user_id) or (im.mailbox='info@nexint.eu' and im.assigned_to=m.user_id and (m.is_admin or exists(select 1 from public.portal_staff s where s.user_id=m.user_id and s.active)))))
 when n.kind in('quote','access','upload') then m.is_admin
 when n.kind='agreement' then exists(select 1 from public.portal_mcnda_assignments a where a.id=n.source_id and a.user_id=m.user_id and a.status not in('cancelled'))
 else false end);
$$;
create function portal_private.hub_enqueue(p_user uuid,p_kind text,p_source uuid,p_mailbox text default null) returns void language plpgsql security definer set search_path='' as $$declare v uuid;begin
 insert into portal_private.hub_notifications(user_id,kind,source_id,mailbox) values(p_user,p_kind,p_source,p_mailbox) on conflict do nothing returning id into v;
 if v is not null then insert into portal_private.hub_push_queue(device_id,event_id) select d.id,v from portal_private.hub_push_devices d where d.user_id=p_user;end if;
end;$$;
create function portal_private.hub_capture() returns trigger language plpgsql security definer set search_path='' as $$declare u uuid; k text;begin
 if TG_TABLE_NAME='portal_inbox_messages' then
  if new.received_at<now()-interval '1 day' or 'outgoing_draft'=any(new.flags) or 'internal_notification'=any(new.flags) then return new;end if;
  if TG_OP='INSERT' then for u in select m.user_id from public.portal_members m join public.portal_inbox_mailboxes b on b.owner_user_id=m.user_id where b.address=new.mailbox and m.active and m.is_admin loop perform portal_private.hub_enqueue(u,'mail',new.id,new.mailbox);end loop;end if;
  if new.mailbox='info@nexint.eu' and new.assigned_to is not null then perform portal_private.hub_enqueue(new.assigned_to,'mail',new.id,new.mailbox);end if;
 elsif TG_TABLE_NAME='portal_mcnda_assignments' then
  if new.status='assigned' then perform portal_private.hub_enqueue(new.user_id,'agreement',new.id);end if;
 else
  k:=case TG_TABLE_NAME when 'portal_quote_requests' then 'quote' when 'portal_access_requests' then 'access' else 'upload' end;
  for u in select user_id from public.portal_members where active and is_admin loop perform portal_private.hub_enqueue(u,k,new.id);end loop;
 end if;return new;
end;$$;
create trigger hub_new_mail after insert or update of assigned_to on public.portal_inbox_messages for each row execute function portal_private.hub_capture();
create trigger hub_new_quote after insert on public.portal_quote_requests for each row execute function portal_private.hub_capture();
create trigger hub_new_access after insert on public.portal_access_requests for each row execute function portal_private.hub_capture();
create trigger hub_new_upload after insert on public.portal_submissions for each row execute function portal_private.hub_capture();
create trigger hub_new_agreement after insert or update of status on public.portal_mcnda_assignments for each row execute function portal_private.hub_capture();

create function public.hub_notifications() returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.is_active() or not portal_private.session_mfa_allowed() then raise exception 'Active account and verification required';end if;
 return jsonb_build_object('unread',(select count(*) from portal_private.hub_notifications n where n.user_id=auth.uid() and n.read_at is null and portal_private.hub_event_allowed(n)),
 'items',coalesce((select jsonb_agg(to_jsonb(x) order by x.created_at desc) from (select n.id,n.kind,n.created_at,n.read_at from portal_private.hub_notifications n where n.user_id=auth.uid() and portal_private.hub_event_allowed(n) order by n.created_at desc limit 40)x),'[]'::jsonb));end;$$;
create function public.hub_notification_read(p_id uuid default null) returns void language plpgsql security definer set search_path='' as $$begin
 if not portal_private.is_active() then raise exception 'Active account required';end if;
 update portal_private.hub_notifications set read_at=now() where user_id=auth.uid() and read_at is null and (p_id is null or id=p_id);end;$$;
create function public.hub_push_subscribe(p_subscription jsonb,p_origin text,p_language text default 'en') returns uuid language plpgsql security definer set search_path='' as $$declare v uuid; ep text:=p_subscription->>'endpoint';begin
 if not portal_private.is_active() or not portal_private.session_mfa_allowed() then raise exception 'Active account and verification required';end if;
 if length(ep)>4096 or ep !~ '^https://([A-Za-z0-9-]+[.])*push[.]apple[.]com/[^[:space:]]+$' and ep !~ '^https://fcm[.]googleapis[.]com/[^[:space:]]+$' and ep !~ '^https://([A-Za-z0-9-]+[.])*push[.]services[.]mozilla[.]com/[^[:space:]]+$' then raise exception 'Unsupported push endpoint';end if;
 if coalesce(p_subscription->'keys'->>'p256dh','') !~ '^[A-Za-z0-9_-]{80,90}={0,2}$' or coalesce(p_subscription->'keys'->>'auth','') !~ '^[A-Za-z0-9_-]{20,24}={0,2}$' then raise exception 'Invalid push keys';end if;
 if p_origin not in('https://nexint.eu','https://hub.nexint.eu') then raise exception 'Invalid app origin';end if;
 perform pg_advisory_xact_lock(hashtext(auth.uid()::text));
 if exists(select 1 from portal_private.hub_push_devices where endpoint=ep and user_id<>auth.uid()) then raise exception 'Sign out of the previous account before enabling notifications';end if;
 if not exists(select 1 from portal_private.hub_push_devices where endpoint=ep) and (select count(*) from portal_private.hub_push_devices where user_id=auth.uid())>=8 then raise exception 'Device limit reached';end if;
 insert into portal_private.hub_push_devices(user_id,endpoint,keys,origin,language) values(auth.uid(),ep,p_subscription->'keys',p_origin,case when p_language in('nl','de','es','ar') then p_language else 'en' end) on conflict(endpoint) do update set keys=excluded.keys,origin=excluded.origin,language=excluded.language,updated_at=now() returning id into v;return v;
end;$$;
create function public.hub_push_unsubscribe(p_endpoint text) returns void language plpgsql security definer set search_path='' as $$begin delete from portal_private.hub_push_devices where user_id=auth.uid() and endpoint=p_endpoint;end;$$;
create function public.hub_push_key() returns text language plpgsql stable security definer set search_path='' as $$begin if not portal_private.is_active() then raise exception 'Active account required';end if;return(select vapid->>'publicKey' from portal_private.hub_push_config);end;$$;

-- Worker-only RPCs; no browser can read private keys or other users' endpoints.
create function public.hub_push_worker_config(p_keys jsonb default null) returns jsonb language plpgsql security definer set search_path='' as $$begin
 if p_keys is not null then update portal_private.hub_push_config set vapid=p_keys where vapid is null;end if;
 return(select jsonb_build_object('vapid',vapid,'token',worker_token) from portal_private.hub_push_config);end;$$;
create function public.hub_push_claim() returns jsonb language plpgsql security definer set search_path='' as $$declare result jsonb;begin
 with candidates as (select q.id from portal_private.hub_push_queue q join portal_private.hub_push_devices d on d.id=q.device_id join portal_private.hub_notifications n on n.id=q.event_id where q.sent_at is null and q.attempts<5 and q.next_at<=now() and (q.lease is null or q.leased_at<now()-interval '3 minutes') and n.created_at>now()-interval '1 day' and n.read_at is null and portal_private.hub_event_allowed(n) order by q.next_at limit 20 for update of q skip locked),claimed as (update portal_private.hub_push_queue q set lease=gen_random_uuid(),leased_at=now(),attempts=attempts+1 where id in(select id from candidates) returning q.*)
 select coalesce(jsonb_agg(jsonb_build_object('id',q.id,'lease',q.lease,'subscription',jsonb_build_object('endpoint',d.endpoint,'keys',d.keys),'origin',d.origin,'language',d.language,'kind',n.kind,'unread',(select count(*) from portal_private.hub_notifications nn where nn.user_id=d.user_id and nn.read_at is null and portal_private.hub_event_allowed(nn)))),'[]'::jsonb) into result from claimed q join portal_private.hub_push_devices d on d.id=q.device_id join portal_private.hub_notifications n on n.id=q.event_id;return result;
end;$$;
create function public.hub_push_finish(p_id uuid,p_lease uuid,p_status integer) returns void language plpgsql security definer set search_path='' as $$declare d uuid;begin
 if p_status in(404,410) then select device_id into d from portal_private.hub_push_queue where id=p_id and lease=p_lease;delete from portal_private.hub_push_devices where id=d;return;end if;
 update portal_private.hub_push_queue set sent_at=case when p_status between 200 and 299 then now() else null end,last_status=p_status,next_at=now()+interval '5 minutes',lease=null,leased_at=null where id=p_id and lease=p_lease;
end;$$;
revoke all on function portal_private.hub_event_allowed(portal_private.hub_notifications),portal_private.hub_enqueue(uuid,text,uuid,text),portal_private.hub_capture() from public,anon,authenticated,service_role;
revoke all on function public.hub_notifications(),public.hub_notification_read(uuid),public.hub_push_subscribe(jsonb,text,text),public.hub_push_unsubscribe(text),public.hub_push_key(),public.hub_push_worker_config(jsonb),public.hub_push_claim(),public.hub_push_finish(uuid,uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.hub_notifications(),public.hub_notification_read(uuid),public.hub_push_subscribe(jsonb,text,text),public.hub_push_unsubscribe(text),public.hub_push_key() to authenticated;
grant execute on function public.hub_push_worker_config(jsonb),public.hub_push_claim(),public.hub_push_finish(uuid,uuid,integer) to service_role;
commit;
