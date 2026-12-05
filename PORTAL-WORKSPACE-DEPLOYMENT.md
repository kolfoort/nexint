# Nexora workspace and Escrow.com sandbox

This upgrade uses the existing Nexora Supabase project, existing RLS, MFA, private storage, e-mail delivery, PDF generation and signature procedures. It does not import the fictional browser prototype or its role switcher. No production agreement is signed as part of deployment checks.

## Deploy order

1. Apply `supabase/migrations/20261205110000_escrow_sandbox.sql` to Nexora. This only adds two sandbox tables and four constrained RPCs; it does not change existing records, roles, policies or signing assets. Save/share/claim RPCs require administrator status and MFA. Client reads require explicit sharing and the assigned recipient. Brokers do not inherit escrow access from client links.
2. Deploy `escrow-sandbox` Edge function, including `escrow-core.js`. JWT gateway remains enabled; the handler validates the actual user JWT in `x-portal-authorization`, `my_portal_security`, administrator status and the allowed origin. The public gateway key does not grant user authority.
3. Configure server-only secrets `ESCROW_SANDBOX_EMAIL`, `ESCROW_SANDBOX_API_KEY`, and comma-separated `ESCROW_SANDBOX_ALLOWED_EMAILS` for the authorised sandbox test participants. Never place keys in public browser configuration or Git. No secrets means provider creation fails closed; drafts can still be saved. Seller must match sandbox API account. Buyer must match the assigned portal account. The provider endpoint is hardcoded to sandbox.
4. Publish `workspace.html`, `workspace.css`, `workspace.js`, `workspace-model.js`, `workspace-nav.js`, `escrow-workspace.js`, `escrow-core.js` and the small navigation changes to `portal-security.js`, `portal.js`, `site-account.js`. Old direct links remain valid. No existing signature/PDF/upload/e-mail implementation is replaced.
5. Account holder signs in personally with MFA. Confirm existing document upload and preview, review/release, document-bound e-mail confirmation, client signature, Nexora-last approval and immutable final PDF using clearly labelled non-binding test documents. Such actions are not performed by the deployment agent on a user's behalf.
6. With authorised sandbox accounts, save a sandbox concept, explicitly share, explicitly create, check provider ID and refetch status. Fees displayed before provider creation are indicative Standard fees, excluding additional charges. Provider-confirmed fee details are shown in the snapshot. No live funding/release endpoint exists.

## Failure handling

The provider POST is claimed once in the database. Double clicks/concurrent requests are rejected. Timeout, invalid response, crash or uncertain completion must be reconciled in the sandbox account using `NEXORA SANDBOX <uuid>`; no automatic create retry. A crash may leave `submitting`; do not reset it merely to try again. A verified provider ID can be reconciled by the project owner after checking the matching amount, currency, parties and unique description, retaining the audit record. This module does not blindly accept webhook claims; status is fetched through authenticated server API calls.

## Verification

`npm run test:signing` plus all existing visibility, sequence and revision tests; `node tests/escrow-sandbox-test.mjs`. SQL tests run in an isolated PostgreSQL fixture; existing production identity functions are stubbed there, so they do not prove live MFA/mail/OTP delivery. Deployment status and sandbox credential check must be separately recorded.

The work queue is derived from existing source statuses and opens the full original procedure. Multi-party signature eligibility is decided by that procedure, not the queue. The workspace does not invent a separate deal ledger or move existing records. Independent legacy MCNDA assignments and shared MCNDA/JVA threads remain distinct records.

Source: Escrow.com API basics, transaction creation, and fee calculator, checked 5 December 2026. Bulk commodity suitability and live commercial approval remain a separate provider decision.

## Unified shell update

Private legacy URLs now enter the persistent workspace automatically. Functional pages run in a same-origin module frame with the same tab-scoped session and unchanged backend permissions. Their old site headers are hidden only inside this workspace. Module links, exact agreement/client parameters and navigation stay inside the shell. Public enquiry forms remain public when opened directly. Account security can still open independently before MFA to avoid a redirect loop.

The workspace flag dropdown saves the existing account language preference (NL, EN, DE, ES, AR). Open modules receive the selected language without reloading the editor. Arabic uses right-to-left layout. Business data, provider snapshots and contract bodies are not translated. Existing canonical English contract controls are preserved. Tests: workspace-test.mjs, workspace-shell-test.mjs and workspace-language-test.mjs.
