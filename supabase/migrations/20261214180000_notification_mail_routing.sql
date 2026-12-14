begin;
create or replace function public.hub_notification_target(p_id uuid) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare n portal_private.hub_notifications;
begin
 if not portal_private.is_active() or not portal_private.session_mfa_allowed() then raise exception 'Active account and verification required';end if;
 select * into n from portal_private.hub_notifications where id=p_id and user_id=auth.uid();
 if not found or n.kind<>'mail' or not portal_private.hub_event_allowed(n) then raise exception 'Notification unavailable';end if;
 return jsonb_build_object('message_id',n.source_id);
end;$$;
revoke all on function public.hub_notification_target(uuid) from public,anon,authenticated,service_role;
grant execute on function public.hub_notification_target(uuid) to authenticated;
create or replace function public.hub_push_claim() returns jsonb language plpgsql security definer set search_path='' as $$declare result jsonb;begin
 with candidates as (select q.id from portal_private.hub_push_queue q join portal_private.hub_push_devices d on d.id=q.device_id join portal_private.hub_notifications n on n.id=q.event_id where q.sent_at is null and q.attempts<5 and q.next_at<=now() and (q.lease is null or q.leased_at<now()-interval '3 minutes') and n.created_at>now()-interval '1 day' and n.read_at is null and portal_private.hub_event_allowed(n) order by q.next_at limit 20 for update of q skip locked),claimed as (update portal_private.hub_push_queue q set lease=gen_random_uuid(),leased_at=now(),attempts=attempts+1 where id in(select id from candidates) returning q.*)
 select coalesce(jsonb_agg(jsonb_build_object('id',q.id,'lease',q.lease,'subscription',jsonb_build_object('endpoint',d.endpoint,'keys',d.keys),'origin',d.origin,'language',d.language,'kind',n.kind,'event_id',n.id,'unread',(select count(*) from portal_private.hub_notifications nn where nn.user_id=d.user_id and nn.read_at is null and portal_private.hub_event_allowed(nn)))),'[]'::jsonb) into result from claimed q join portal_private.hub_push_devices d on d.id=q.device_id join portal_private.hub_notifications n on n.id=q.event_id;return result;
end;$$;

commit;
