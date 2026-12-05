# Security hunter ledger

- 2026-12-05 | FIXED     | mcp-auth    | Only set the txn-binding cookie on redirects to the login page | mcp_server/mcp_server/server.py
- 2026-12-05 | DOWNGRADED| mcp-auth    | Redirect allowlist compares canonical_resource(uri), which drops query/fragment, so clients may register allowlisted callbacks with arbitrary query params (RFC 9700 wants exact match); harmless once the cookie fix lands, but worth tightening | mcp_server/mcp_server/auth.py
- 2026-12-05 | NO-FINDING| mcp-auth    | Also reviewed: refresh rotation/replay, code single-use + client binding, audience check, lockout + completed-login replay accounting, /register eviction — nothing else cleared the bar. Note: `uv run --directory mcp_server --no-sync pytest` needs PYTHONPATH=../connector (config.py imports connector) |
