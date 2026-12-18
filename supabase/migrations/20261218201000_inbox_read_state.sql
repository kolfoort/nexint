begin;
create table portal_private.inbox_read_receipts(user_id uuid not null references public.portal_members(user_id),message_id uuid not null references public.portal_inbox_messages(id) on delete cascade,read_at timestamptz not null default now(),primary key(user_id,message_id));
alter table portal_private.inbox_read_receipts enable row level security;
revoke all on portal_private.inbox_read_receipts from public,anon,authenticated,service_role;
create function public.inbox_read_states(p_ids uuid[]) returns jsonb language plpgsql stable security definer set search_path='' as $$begin
 if not portal_private.is_active() or not portal_private.session_mfa_allowed() then raise exception 'Active verified account required';end if;
 if coalesce(cardinality(p_ids),0)>100 then raise exception 'Too many messages';end if;
 return coalesce((select jsonb_object_agg(m.id, r.read_at) from public.portal_inbox_messages m left join portal_private.inbox_read_receipts r on r.message_id=m.id and r.user_id=auth.uid() where m.id=any(p_ids) and portal_private.inbox_allowed(m.id)),'{}'::jsonb);
end;$$;
create function public.inbox_mark_read(p_id uuid) returns void language plpgsql security definer set search_path='' as $$begin
 if not portal_private.is_active() or not portal_private.session_mfa_allowed() or not portal_private.inbox_allowed(p_id) then raise exception 'Message access required';end if;
 insert into portal_private.inbox_read_receipts(user_id,message_id) values(auth.uid(),p_id) on conflict do nothing;
 update portal_private.hub_notifications set read_at=coalesce(read_at,now()) where user_id=auth.uid() and kind='mail' and source_id=p_id;
end;$$;
revoke all on function public.inbox_read_states(uuid[]),public.inbox_mark_read(uuid) from public,anon,authenticated,service_role;
grant execute on function public.inbox_read_states(uuid[]),public.inbox_mark_read(uuid) to authenticated;
commit;
