# Security hunter ledger

One line per entry, newest last. Statuses: FIXED (merged PR), DOWNGRADED (real concern, needs a human), NO-FINDING (area swept).

- 2026-12-13 | FIXED     | connector   | Keep malformed Matrix events from killing the adapter's sync loop | connector/connector/adapters/matrix.py
- 2026-12-13 | DOWNGRADED| connector   | Item-feedback 👍/👎 (ConnectorHandler -> ItemFeedback.handle_vote) ignores frame trust: any Matrix room member can trigger upvote actions (copy into shared repo, notify peer agent) and append to feedback-pending.jsonl unlabelled — policy call (owner-only curation?) for a human | lib/tri_onyx/connector_handler.ex
- 2026-12-13 | DOWNGRADED| connector   | Slack agent output is posted as raw mrkdwn (markdown_to_mrkdwn is a pass-through): tainted agent text can emit <!channel>/<!everyone> pings and disguised <url|label> links | connector/connector/formatting.py
