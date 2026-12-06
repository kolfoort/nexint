-- Repair only missing source text. Approved outgoing payloads remain immutable.
create function public.inbox_body_repair_candidates(p_mailbox text,p_validity text) returns jsonb language sql stable security definer set search_path='' as $$select coalesce(jsonb_agg(to_jsonb(m)),'[]'::jsonb) from (select id,imap_uid,message_id,sender,subject from public.portal_inbox_messages where mailbox=p_mailbox and uid_validity=p_validity and trim(body)='' and not('outgoing_draft'=any(flags)) order by received_at desc limit 10)m$$;
create function public.inbox_store_repaired_body(p_id uuid,p_body text) returns void language plpgsql security definer set search_path='' as $$begin
 if length(trim(coalesce(p_body,''))) not between 1 and 300000 then raise exception 'Readable source text required';end if;
 update public.portal_inbox_messages set body=p_body,summary=null,revision=revision+case when status in('new','draft','awaiting_approval') then 1 else 0 end,ai_lease=null,updated_at=now()
 where id=p_id and trim(body)='' and not('outgoing_draft'=any(flags));
end$$;
revoke all on function public.inbox_body_repair_candidates(text,text),public.inbox_store_repaired_body(uuid,text) from public,anon,authenticated,service_role;
grant execute on function public.inbox_body_repair_candidates(text,text),public.inbox_store_repaired_body(uuid,text) to service_role;
