# Security Hunter Ledger

One line per entry, newest last. Statuses: `FIXED` (PR opened), `DOWNGRADED`
(real concern, a human should look), `NO-FINDING` (area swept, nothing cleared the bar).

- 2026-12-23 | FIXED     | gateway-http | SendEmail re-read the draft from the agent-writable tree after human approval, so an agent could swap recipient/body while approval was pending; the draft is now loaded once and the approved copy is sent | lib/tri_onyx/agent_session.ex, lib/tri_onyx/connectors/email.ex
- 2026-12-23 | DOWNGRADED| gateway-http | Email.Poller: a mail whose decoded body is not valid UTF-8 (e.g. a top-level application/octet-stream part) makes `write_email_dir/4` raise Jason.EncodeError outside any rescue. By code reading that kills the poller before last_uid is persisted, so it refetches the same mail on every restart and may exhaust the supervisor's restart limit. The raise was reproduced, the restart loop was not. Good candidate for the next gateway-http run | lib/tri_onyx/connectors/email.ex
