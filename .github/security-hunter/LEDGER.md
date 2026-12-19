# Security hunter ledger

- 2026-12-19 | FIXED     | mcp-auth    | Bound the /register body so DCR records cannot grow the OAuth store without limit | mcp_server/mcp_server/server.py
- 2026-12-19 | NO-FINDING| mcp-auth    | Also reviewed: SDK token/revoke/authorize handlers (refresh scope subset, revoke client binding, PKCE S256, redirect round-trip), redirect allowlist vs pydantic URL normalisation (backslash/userinfo/fragment tricks normalised before canonical_resource), MCP `/`-command guard vs SystemCommand.parse whitespace sets (Python split ⊇ PCRE \s, no bypass), make_room_id client binding — nothing else cleared the bar |
