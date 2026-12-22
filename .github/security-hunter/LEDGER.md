# Security hunter ledger

One line per entry, newest last. Statuses: FIXED (fixed in the PR that added the line), DOWNGRADED (real concern, not fixed here), NO-FINDING (area swept, nothing cleared the bar).

- 2026-12-22 | FIXED     | gateway-http | Read gh argv the way gh does (`-XPUT`, repeated `-X`, `-f --method=GET`, `pr -R view merge`), so the GitHub tool cannot merge PRs or write via the API without approval | lib/tri_onyx/github/command_policy.ex
- 2026-12-22 | DOWNGRADED| gateway-http | `gh api -X GET -H "X-HTTP-Method-Override: PUT"` is classified as read-only; whether GitHub honours the override on a GET was not tested (needs a live API) | lib/tri_onyx/github/command_policy.ex
