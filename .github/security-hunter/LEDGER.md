# Security hunter ledger

- 2026-12-14 | FIXED     | risk-model  | Classify Grep/Glob over external paths like Read (taint bypass) | lib/tri_onyx/information_classifier.ex, lib/tri_onyx/taint_matrix.ex
- 2026-12-14 | DOWNGRADED| risk-model  | BCP responses never raise controller taint (session skips elevation on channel_mode :bcp); docs/bcp.md promises one-level step-down, agent docs say taint-neutral, InformationClassifier.classify_bcp/2 is unused — design decision needed | lib/tri_onyx/agent_session.ex
- 2026-12-14 | DOWNGRADED| risk-model  | controlled_path?/1 uses a bare "/workspace" prefix, so "/workspace-x/..." counts as controlled; needs a writable sibling dir to matter | lib/tri_onyx/information_classifier.ex
- 2026-12-14 | DOWNGRADED| risk-model  | RiskManifest.rebuild_entries parses `git log --name-status` without -z/core.quotePath=false, so non-ASCII paths get quoted keys after a restart (lookups miss; fail-safe today via unlabeled/GitProvenance fallbacks) | lib/tri_onyx/risk_manifest.ex
- 2026-12-14 | NO-FINDING| risk-model  | Also reviewed: Sanitizer (keys/depth/limits), RiskScorer.exceeds?/start gate, RateLimiter (race already in open PR), max_labels_for_prefixes prefix matching, inter-agent sender levels (open PR) |
