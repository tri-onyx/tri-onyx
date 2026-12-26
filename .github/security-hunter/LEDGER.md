# Security hunter ledger

- 2026-12-26 | FIXED     | mcp-auth    | Stop one client's /authorize flood evicting the operator's parked login | mcp_server/mcp_server/auth.py
- 2026-12-26 | DOWNGRADED| mcp-auth    | client_ip keys per-IP limits on the full IPv6 address, so one host rotating within its /64 gets a fresh login/register budget each time; consider keying IPv6 on the /64 | mcp_server/mcp_server/server.py
- 2026-12-26 | DOWNGRADED| mcp-auth    | POST /login takes a login_guard slot and sleeps the global backoff before the lockout and txn checks, so once the global threshold is reached queued junk attempts (cookie == made-up txn) may delay the operator's login; needs a timing repro | mcp_server/mcp_server/server.py
