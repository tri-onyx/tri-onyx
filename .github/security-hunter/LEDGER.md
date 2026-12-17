# Security hunter ledger

- 2026-12-17 | FIXED     | sandbox-exec | Keep agent-controlled files from steering the root, pre-lockdown plugin dep install | runtime/entrypoint.sh
- 2026-12-17 | DOWNGRADED| sandbox-exec | `bcp_response` pops any pending query by id without checking the responding session is `query.to`; ids are uuid4 from the controller's runtime, so not exploitable unless an id leaks | lib/tri_onyx/agent_session.ex, lib/tri_onyx/bcp/channel.ex
- 2026-12-17 | DOWNGRADED| sandbox-exec | Speak/SubmitImage/SubmitPage/SubmitItem requests are served without checking the tool is in `definition.tools`; any process in the container can write frames to the runner's stdout | lib/tri_onyx/agent_session.ex
