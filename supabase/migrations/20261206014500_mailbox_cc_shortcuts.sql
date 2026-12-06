-- Owner-only mailbox context carries private CC shortcuts; never embed personal contacts in public assets.
alter table public.portal_inbox_mailboxes add column cc_shortcuts text[] not null default '{}';
alter table public.portal_inbox_mailboxes add constraint inbox_mailbox_cc_shortcuts_valid check(cardinality(cc_shortcuts)<=12 and cc_shortcuts=portal_private.inbox_addresses(cc_shortcuts));
