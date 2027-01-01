# Security Hunter Ledger

- 2027-01-01 | FIXED     | sandbox-exec | Browser setup ran root `chown` on agent-writable /workspace/.playwright-cli, following a planted symlink and giving tri_onyx ownership of e.g. the container's /etc | runtime/entrypoint.sh
- 2027-01-01 | DOWNGRADED| sandbox-exec | Agent containers run without `--security-opt no-new-privileges`, and NET_ADMIN/SETUID stay in the bounding set after gosu, so any root foothold via a setuid binary could undo the iptables lockdown; whether the flag breaks any agent needs a live check | lib/tri_onyx/sandbox.ex
