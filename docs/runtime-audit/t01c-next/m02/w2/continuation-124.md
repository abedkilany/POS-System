# M02-W2 continuation 124

**Prior head:** `55113e1cea7e4890141f497ca8042c180df26362`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source-only permission-contract review and structural checks. No test, analyzer, build, application, or runtime execution. `SEC-014.permissions` remains MISSING / NOT_RUN.

## SEC-014 actor policy gap

The suspended-client LoginGate renders the resume-status button whenever `_checkingSuspension` is false (`lib/features/security/login_gate_page.dart:221-235`). The handler only rejects a non-client identity and otherwise invokes the active sync engine; it does not check a role or permission (`lib/features/security/login_gate_page_methods_01.dart:67-92`). Because the action may need to remain available while suspension blocks normal login, source alone does not establish whether an unauthenticated suspended client is authorized or which permission gate should apply.

No approved actor policy or actor-driven witness establishes an expected allow/deny outcome. Keep MISSING / NOT_RUN until that recovery-action authorization contract is available.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
