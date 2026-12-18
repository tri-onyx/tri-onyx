# Security hunter ledger

One line per entry, newest last. Statuses: FIXED (landed with the PR that added the line), DOWNGRADED (real concern, needs a human), NO-FINDING (area swept, nothing cleared the bar).

- 2026-12-18 | FIXED     | repo-store  | Label temp-file-named paths so they can't reach main unlabeled (commit_session + Sweeper) | lib/tri_onyx/workspace.ex, lib/tri_onyx/repo_store/sweeper.ex
- 2026-12-18 | DOWNGRADED| repo-store  | A shared repo named `agents` resolves to trees/_ro/agents, the parent of every agent's _ro checkout (refresh_ro's `git clean -fd` would wipe them; a reader would see all agent repos). Reachable only via definitions, which agents with `repos_write: definitions` (introspector) can author — needs a design decision on reserved repo names / agent-authored definitions | lib/tri_onyx/repo_store.ex, lib/tri_onyx/agent_definition.ex
- 2026-12-18 | DOWNGRADED| repo-store  | GitProvenance.file_sensitivity returns :low for files with no trailer/history, contradicting Workspace.unlabeled_levels ({:high,:high}); only matters on manifest misses | lib/tri_onyx/git_provenance.ex
- 2026-12-18 | NO-FINDING| repo-store  | Also reviewed (already covered by open PRs): agent-tree symlinks followed by gateway reads (#64/#71/#75/#76/#83), nested .git (#87), pathspec magic in commit_and_push (#86), SubmitPage labels (#91), sweep ordering (#89), concurrent-session laundering (#98), trailer forging (#39) |
