# Security hunter ledger

One line per entry, newest last. Statuses: FIXED, DOWNGRADED, NO-FINDING.

- 2026-12-03 | FIXED     | sandbox-exec | Restrict SubmitItem to article/listing so agents can't forge connector control frames | lib/tri_onyx/agent_session.ex
- 2026-12-03 | DOWNGRADED| sandbox-exec | AgentSession handlers for submit_image/submit_page/speak/send_message/bcp_query never check the matching tool is in definition.tools; a Bash-capable agent can write protocol frames to the runner's stdout via /proc, so the runtime-side allow-list is not a boundary (email/calendar covered by #47) | lib/tri_onyx/agent_session.ex
- 2026-12-03 | DOWNGRADED| sandbox-exec | GitHub CommandPolicy does not pin gh -R/--repo or `gh api repos/<other>/...` to github_repo; only exploitable with a shared default token (documented trade-off), needs a policy decision | lib/tri_onyx/github/command_policy.ex
- 2026-12-03 | DOWNGRADED| sandbox-exec | send_email/save_draft/calendar draft paths use String.starts_with?(host, agent_dir) without a trailing "/" (sibling trees under trees/<agent>/ match); low impact, fold into agent_host_path when the symlink PRs (#64/#71/#75/#76) land | lib/tri_onyx/agent_session.ex
