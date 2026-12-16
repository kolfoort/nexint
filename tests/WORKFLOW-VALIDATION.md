# Hub workflow validation

The three workflow tests run against isolated PGlite databases built from the existing migration fixtures. They never connect to the production database, real SMTP, payment provider or signing-email service.

- `workflow-browser-integration-test.mjs`: the real CRM module, three separate browser contexts, SQL persistence, reopening, lead assignment and immediate former-owner denial at 390/1440 pixels.
- `workflow-administration-browser-test.mjs`: the real HR/Finance modules and SQL writes, save/reopen, retained HR input after simulated connection failure, exact totals, stale revision refusal and customer isolation at 390/1440 pixels.
- `workflow-contract-signing-test.mjs`: real contract actions and confirmation consumption, two counterparties followed by Nexora, actual Edge PDF packaging code, final download/hash and immutable signatures. Identity sessions, delivery of signing codes and drawn images are fixtures. This is not a real legal signing ceremony.

Install the existing validation dependencies. Browser tests additionally need Playwright, Chrome and the local static server used by this workspace on port 8771. Set `NEXORA_QA_PLAYWRIGHT_MODULE` to the installed Playwright module and `NEXORA_QA_CHROME` to the browser executable if these differ from the workstation defaults. Serve the TRADING directory, including the blank `outputs/nexora-hub-audit/fixture.html`. Browser RPC bridges call the local database directly; mock CRM/HR/Finance write responses are not used.

Other suites separately cover handler authorization, raw-table permissions, MFA, approved email payloads, mailbox isolation, notification routing, billing reconciliation and uploaded PDF validation. A passing local suite does not prove external mailbox delivery or a real user's MFA/OTP session.
