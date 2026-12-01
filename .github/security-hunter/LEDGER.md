# Security Hunter Ledger

One line per entry, newest last.

- 2026-12-01 | FIXED     | frontend    | Restrict dashboard img-src so agent markdown images can't exfiltrate past the agent's network policy | frontend/trionyx_ui/settings.py
- 2026-12-01 | DOWNGRADED| frontend    | Agent-submitted HTML pages (/workspace/pages, CSP `sandbox allow-scripts`) can still fetch() arbitrary origins once the operator opens one — one-click exfil channel for network:none agents; needs a connect-src/default-src policy on the page response (gateway + frontend) and a decision on what pages may load | frontend/trionyx_ui/views/chat.py, lib/tri_onyx/router.ex
- 2026-12-01 | DOWNGRADED| frontend    | GET /agents/<name>/ starts an inactive agent (verified_input trigger) as a side effect — cross-site GET can spin up sessions; cost/DoS only | frontend/trionyx_ui/views/chat.py
