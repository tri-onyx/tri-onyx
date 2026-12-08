# Security Hunter Ledger

One line per entry, newest last.

- 2026-12-08 | FIXED     | frontend | Dashboard accepted any Host header (`ALLOWED_HOSTS = ["*"]`), so a DNS-rebinding web page became same-origin with the unauthenticated loopback dashboard and passed CSRF (Origin == Host) — could approve pending BCP/action approvals, edit agents, send verified prompts | frontend/trionyx_ui/settings.py
- 2026-12-08 | DOWNGRADED| frontend | `send_message`/`bcp_query` events carry an agent-chosen `to`; message.html runs it through `{% url 'agent-chat' %}`, so a `to` containing `/` (or empty) raises NoReverseMatch and 500s the whole chat/history page for that session (agent can hide its session transcript from the dashboard). Fix: validate `to` gateway-side or build the href without reverse() | frontend/trionyx_ui/templates/partials/message.html
- 2026-12-08 | DOWNGRADED| frontend | GET /agents/<name>/ calls gateway.start_agent (trigger_type verified_input) as a side effect — state change on a safe method, cross-site triggerable via <img>. Only starts an idle session (no prompt), so low impact | frontend/trionyx_ui/views/chat.py
- 2026-12-08 | NO-FINDING| frontend | Also checked: agent_started.html JS-string interpolation of gateway_sse_url (autoescape blocks quote breakout), graph.js `information_sources[0]` innerHTML sink (unreachable: GET /agents list doesn't include information_sources), approvals dropdown escaping, BCP `category` (integer-guarded in AgentPort), `?`-in-path-param proxying in gateway.py |
