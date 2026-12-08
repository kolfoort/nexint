begin;
alter table public.portal_companies add column is_test boolean not null default false;
update public.portal_companies set is_test=true,details=jsonb_set(details,'{B_COMPANY}','"VIP Capital"'::jsonb),updated_at=now() where id='12c54518-9b88-4491-a747-8fc90dbb4ae9' and details->>'B_EMAIL'='jp@vipcapital.eu';
update public.portal_crm_items set archived=true,revision=revision+1,updated_at=now() where id in('20cbb003-7dc8-4e99-8bd9-9821ace2a224','76a75821-71e4-4167-8387-72e565a407ba') and not archived;
NOTIFY pgrst,'reload schema';
commit;
