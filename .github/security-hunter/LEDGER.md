# Security hunter ledger

- 2026-12-02 | FIXED     | gateway-http | Reject connector registration when the configured token is empty; compare it in constant time | lib/tri_onyx/connector_handler.ex
- 2026-12-02 | DOWNGRADED| gateway-http | Whole gateway HTTP API (agent start/prompt, approvals, /connectors/ws) is unauthenticated; agents with docker access are attached to the compose network and can reach gateway:4000 — redesign (auth plug), not a small fix | lib/tri_onyx/router.ex, lib/tri_onyx/sandbox.ex
- 2026-12-02 | DOWNGRADED| gateway-http | extract_source_ip trusts client-supplied CF-Connecting-IP / first X-Forwarded-For hop for webhook IP allowlist + rate limit; only safe behind Cloudflare (gateway is localhost-bound by default) | lib/tri_onyx/router.ex
- 2026-12-02 | DOWNGRADED| gateway-http | cidr_match? mixes address families: an IPv6 source with zero high bits (e.g. ::1, ::ffff:a.b.c.d) matches any IPv4 CIDR allowlist entry | lib/tri_onyx/webhook_receiver.ex
