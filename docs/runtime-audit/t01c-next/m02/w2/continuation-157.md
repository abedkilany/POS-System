# M02-W2 continuation 157

**Prior head:** `1de9a71bb45a06129c41511d2430d2c372750946`.

**Agent configuration:** launched with `gpt-6-luna` / `high`; no independent runtime readback is exposed.

**Execution:** strengthened the existing unrun SEC-006 failure witness with explicit reload recovery assertions and updated its evidence note. No test, analyzer, build, application, or Actions execution. `SEC-006.failure_atomicity` remains MISSING / NOT_RUN.

## SEC-006 user-delete failure recovery observation

After the existing injected soft-delete failure checks the in-memory delete intent and durable active row, the test now removes its trigger and calls `reloadAllAfterDatabaseChange`. It then verifies the user is restored as active from SQLite and the non-durable staged delete is absent from the reloaded sync projection. This adds the post-failure reload outcome to the existing split witness (`test/runtime_audit_w16_security_accounts_test.dart:560-640`). It does not turn the failed delete into an atomic operation or define compensation without reload.

## Structural checks

- `git diff --check` passed.
- Evidence JSON parses and records the additional post-failure outcome as NOT_RUN.
