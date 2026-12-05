begin;
-- Fixed, explicitly authorised internal destinations only; no client queue grants.
alter table public.portal_mail_delivery_checks drop constraint if exists portal_mail_delivery_checks_recipient_check;
alter table public.portal_mail_delivery_checks add constraint delivery_check_fixed_recipients check(recipient in('jp@vipcapital.eu','info@nexint.eu'));
commit;
