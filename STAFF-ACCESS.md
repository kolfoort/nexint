# Nexora employee access

Employees are separate from external clients and brokers. The canonical role registry is `portal_staff`; user-editable Auth metadata never grants a role. All employee accounts require verified MFA/AAL2. Existing administrator accounts are preserved. No existing account is promoted during installation.

Management can explicitly invite @nexint.eu employees or confirm a role on an existing Nexora account that is not linked to an external company. Management role grants full administrator access; Legal, Finance and Sales / Operations do not set `is_admin`. Current self-access and existing legacy administrator access cannot be changed through the employee role form. Deactivation and assignment withdrawal take effect on subsequent server calls, independent of a cached JWT.

- Legal: assigned client profile summary, contract data and department review notes. Reviews are internal; they do not issue, approve or sign the canonical agreement.
- Finance: assigned profile, financial contract data, department review notes and assigned Escrow.com sandbox drafts/create/status sync. Live funding and release do not exist in this module.
- Sales / Operations: assigned profile and enquiries, review notes and request status changes to in_review/information_required/closed. Setting quoted or issuing an offer requires Management.
- Management: existing full portal controls plus employee invitations, roles, dossier assignments and the last 50 staff reviews.

Restricted employee work is in `staff-workspace.js` via MFA-protected, client-scoped RPCs. Existing signing authority checks, immutable PDFs, OTP confirmation, company access state and final Management countersignature remain unchanged. Internal employees are excluded from external client/recipient selectors. Global staff table access is revoked; callers cannot write a role or assignment directly.

Invitation flow: explicit Management confirmation -> private queue/lease -> Supabase Auth invite -> exact Auth identity/metadata check -> role provisioning. The existing authenticated SMTP setup sends the invitation. Five-language Auth template branches on `nexora_staff_invite`; the original client invitation remains unchanged when that flag is absent. Neither activation URLs nor passwords/MFA secrets are returned to the browser or written to audit logs. A recovered Auth user alone is not treated as proof of email delivery; failed/uncertain attempts need review rather than automatic duplicate emails.

Deploy `20261205130000_staff_accounts.sql`, `staff-invitations`, updated `escrow-sandbox`, the conditional Auth invite template and frontend together. No actual person was invited or granted permissions by the deployment agent. A real mailbox delivery and employee activation test requires an explicitly chosen employee recipient; no such test was sent.

Validation: `tests/staff-permissions-test.mjs` executes the migration and guards in isolated PostgreSQL with simulated Auth and MFA infrastructure. Existing live provider credentials and mail delivery are not exercised by those tests.

Employee lifecycle update: Management > Employees is the only employee administration entry. Per-employee edit, block, reversible removal and restore preserve account/document history. Removal revokes memberships and client assignments; restoring never restores client assignments automatically. The own administrator account and legacy administrator accounts remain protected. Personal Account & Security contains no client dossier management. The lifecycle migration is `20261205143000_staff_lifecycle.sql`.
