# Security hunter ledger

One line per entry, newest last. Statuses: FIXED (in the PR that added the line), DOWNGRADED (real concern, needs a human), NO-FINDING (area swept).

- 2026-12-29 | FIXED     | frontend    | Dashboard approvals dropdown hid email recipients/subject/body and cut gh args at 80 chars, so an agent could get an action approved unseen | frontend/trionyx_ui/views/approvals.py
- 2026-12-29 | DOWNGRADED| frontend    | BCP Cat-3 approvals do not work from the dashboard: GET /bcp/approvals omits the response text being approved and reads item.from_agent on action items (KeyError), and the dropdown calls str methods on the `query` map. Fails closed today, but a fix must show the response text; by code reading only | lib/tri_onyx/router.ex, frontend/trionyx_ui/views/approvals.py
- 2026-12-29 | DOWNGRADED| frontend    | GET /agents/:name/ starts the agent when it is inactive, so any same-origin image or cross-site link the operator's browser loads can start a session; by code reading only, and moving the start to POST changes the page flow | frontend/trionyx_ui/views/chat.py
