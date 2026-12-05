-- Preserve the production safe-update guard: explicitly target the singleton settings row.
create or replace function public.inbox_configure(p_sync boolean,p_send boolean,p_confirm boolean default false) returns void language plpgsql security definer set search_path='' as $$
begin
 if not portal_private.inbox_owner() or p_confirm is distinct from true then raise exception 'Explicit JP confirmation with MFA required';end if;
 update public.portal_inbox_settings set sync_enabled=p_sync,send_enabled=p_send,updated_at=now() where id=true;
 insert into portal_private.inbox_events(actor,event,details) values(auth.uid(),'mode_changed',jsonb_build_object('sync',p_sync,'approved_sending',p_send));
end;$$;
create or replace function public.inbox_sync_finished(p_validity text,p_uid bigint,p_error text default null) returns void language plpgsql security definer set search_path='' as $$begin update public.portal_inbox_settings set uid_validity=p_validity,last_uid=case when uid_validity=p_validity then greatest(last_uid,p_uid) else p_uid end,last_sync_at=now(),last_error=case when p_error is null then null else 'Mailbox sync needs attention' end where id=true;end;$$;
