# Security hunter ledger

One line per entry, newest last. Statuses: FIXED (in the PR that added the line), DOWNGRADED (real concern, needs a human), NO-FINDING (area swept).

- 2026-12-28 | FIXED     | risk-model  | Label files git merged from two sessions with the higher of both sides' labels, so a low session can't relabel high-taint content (was DOWNGRADED 2026-12-25) | lib/tri_onyx/repo_store.ex, lib/tri_onyx/risk_manifest.ex
- 2026-12-28 | DOWNGRADED| gateway-http | Email drafts: `subject`/`in_reply_to` are interpolated into raw headers without rejecting CR/LF, so SaveDraft (no approval) can plant extra headers such as Bcc in a draft the operator later sends; found by reading, not reproduced | lib/tri_onyx/connectors/email.ex
- 2026-12-28 | NO-FINDING| risk-model  | Also reviewed: sanitizer, taint/sensitivity matrices, information_classifier, risk_scorer, session init floors and kill path, GitProvenance override parsing, ItemFeedback label copying. Remaining gaps seen there are already covered by open PRs or earlier ledger entries |
