-- Customer correspondence is the intersection of CRM and existing mailbox permissions.
create or replace function public.crm_correspondence(p_company uuid,p_offset integer default 0) returns jsonb language plpgsql stable security definer set search_path='' as $$
declare emails text[];result jsonb;
begin
 if not portal_private.crm_company_allowed(p_company) then raise exception 'Customer dossier not accessible';end if;
 if p_offset<0 or p_offset>10000 then raise exception 'Invalid offset';end if;
 select coalesce(array_agg(distinct lower(trim(email))),array[]::text[]) into emails from (
 select details->>'B_EMAIL' email from public.portal_companies where id=p_company
 union all select data->>'email' from public.portal_crm_items where company_id=p_company and kind='contact' and not archived
 ) a where email ~* '^[^[:space:]@]+@[^[:space:]@]+[.][^[:space:]@]+$' and not exists(select 1 from public.portal_inbox_mailboxes b where b.address=lower(trim(a.email)));
 with accessible as materialized (
 select m.* from public.portal_inbox_messages m where m.mailbox in('info@nexint.eu','jpk@nexint.eu') and portal_private.inbox_allowed(m.id)
 ), matched as materialized (
 select m.* from accessible m where lower(m.sender)=any(emails) or m.received_to&&emails or m.received_cc&&emails
 or exists(select 1 from public.portal_inbox_desk d where d.message_id=m.id and d.company_id=p_company)
 or exists(select 1 from unnest(regexp_split_to_array(lower(coalesce(m.draft_to,'')),',\s*')) a where trim(a)=any(emails))
 or exists(select 1 from public.portal_inbox_outbox j where j.message_id=m.id and j.state in('sent','delivery_uncertain') and (
 exists(select 1 from unnest(regexp_split_to_array(lower(coalesce(j.payload->>'to','')),',\s*')) a where trim(a)=any(emails))
 or exists(select 1 from jsonb_array_elements_text(coalesce(j.payload->'cc','[]'::jsonb)) a where lower(a)=any(emails))))
 ), events as (
 select 'in:'||m.id event_id,m.id message_id,m.mailbox,'incoming' direction,m.received_at at,m.sender,m.received_to recipients,m.received_cc cc,m.subject,m.body,m.status,m.message_id wire_id,m.reference_ids refs,
 coalesce((select jsonb_agg(jsonb_build_object('name',a.name,'bytes',a.bytes)) from public.portal_inbox_attachments a where a.message_id=m.id),'[]'::jsonb) files
 from matched m where not('outgoing_draft'=any(m.flags))
 union all
 select 'out:'||j.id,m.id,m.mailbox,'outgoing',coalesce(j.sent_at,j.approved_at),j.payload->>'from',regexp_split_to_array(j.payload->>'to',',\s*'),array(select jsonb_array_elements_text(coalesce(j.payload->'cc','[]'::jsonb))),j.payload->>'subject',j.payload->>'body',j.state,j.smtp_message_id,array_remove(array[j.payload->>'in_reply_to'],null),
 coalesce((select jsonb_agg(jsonb_build_object('name',a->>'name','bytes',a->'bytes')) from jsonb_array_elements(coalesce(j.payload->'attachments','[]'::jsonb)) a),'[]'::jsonb)
 from matched m join public.portal_inbox_outbox j on j.message_id=m.id where j.state in('sent','delivery_uncertain')
 ), page as (select * from events order by at desc,event_id limit 101 offset p_offset)
 select jsonb_build_object('events',coalesce((select jsonb_agg(to_jsonb(x) order by at desc,event_id) from (select * from page order by at desc,event_id limit 100)x),'[]'::jsonb),'has_more',(select count(*)>100 from page),'offset',p_offset) into result;
 return result;
end$$;
revoke all on function public.crm_correspondence(uuid,integer) from public,anon,authenticated,service_role;
grant execute on function public.crm_correspondence(uuid,integer) to authenticated;
