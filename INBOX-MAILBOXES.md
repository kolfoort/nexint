# Owned mailboxes

Platform administrator access does not confer access to every mailbox. `info@nexint.eu` owns the general inbox; the separate `jpk@nexint.eu` account owns `jpk@nexint.eu` and `jp@kolfoort.com`. Ownership is checked in database RPCs, attachment/translation access, rewrite leases, approval and send claims. Assigned staff can access only assigned general-inbox dossiers. Personal dossiers cannot be delegated.

The personal account must activate its invitation and enrol its own MFA. Its two mailbox connections and approved sending start disabled.

## Server configuration

TransIP IMAP 993 and SMTP 465, verified TLS. Configure passwords only through Supabase Secrets:

- `NEXORA_JPK_MAIL_PASSWORD` for `jpk@nexint.eu`.
- `KOLFOORT_JP_MAIL_PASSWORD` for `jp@kolfoort.com`.
- Optional separate IMAP passwords: `NEXORA_JPK_IMAP_PASSWORD`, `KOLFOORT_JP_IMAP_PASSWORD`.

Existing info configuration uses `NEXORA_SMTP_PASSWORD`, optionally `NEXORA_INBOX_IMAP_PASSWORD`. No passwords belong in code, browser storage, logs or chat.

After entering credentials, the mailbox owner selects each mailbox and explicitly connects intake. Initial intake imports recent mail only. Approved sending is enabled separately and still requires explicit approval of every saved revision. Cron only imports and prepares drafts; it cannot send. Sent copies use the same mailbox as the approved sender.

## Deployment order

1. Apply `20261206013000_owned_mailboxes.sql` (registry and ownership checks; legacy info approvals still template 5).
2. Deploy the Edge handler and its pinned dependencies, supporting templates 4, 5 and 6.
3. Apply `20261206013100_mailbox_brand_template.sql` to freeze sender, brand and template 6 at approval.
4. Verify Pages assets. Personal intake and send stay disabled until owner configuration.

Kolfoort replies use the retained Kolfoort signature, contact information and bilingual confidentiality notice, signed by Jan Peter Kolfoort, Director. Nexora replies retain NEXA and Nexora branding. Kolfoort drafts are written for Jan Peter Kolfoort in the first person and require his explicit approval before sending.

Validation: `node tests/inbox-mailboxes-test.mjs`, `node tests/inbox-test.mjs`, `node tests/inbox-ui-test.mjs`, `node tests/inbox-handler-test.mjs`, `node tests/inbox-translation-ui-test.mjs`, `node tests/inbox-languages-test.mjs`. Handler tests use fake transports and send no email.

The JP handwritten signature is read from private commission_assets only for the Kolfoort mailbox owner. Approval freezes its exact PNG with the payload digest. SMTP embeds it inline through CID, at 160px wide with original proportions. The private image is never published in the repository or as a public web asset.

All inbox selectors, including the mailbox switcher outside a form, must use the shared Nexora select styling: Arial, navy #002040, full control height, generous padding, white background, gold keyboard focus, responsive width. Never depend solely on form-scoped selectors.

Internal daily call-count quotas for AI intake, manual rewriting and private translations were removed at the owner’s explicit request. Provider credit/rate limits still apply. Ownership, MFA, content validation, leases, duplicate protection and explicit per-message approval remain enforced.
