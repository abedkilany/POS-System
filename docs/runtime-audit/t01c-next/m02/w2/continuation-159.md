# M02-W2 continuation 159

**Prior head:** `806555e2a0eb3b7e0d32ec7e1a1c8561d326e13a`.

**Agent configuration:** launched with `gpt-6-luna` / `high`; no independent runtime readback is exposed.

**Execution:** extended the existing unrun SET-009 failure witness with a post-trigger reload check. No test, analyzer, build, application, or Actions execution. `SET-009.failure_atomicity` remains MISSING / NOT_RUN.

## SET-009 device-name write recovery observation

After the existing `app_identity_v1` settings-write rejection and direct checks of cached attempted name, unchanged settings/mirror preimages, and unchanged durable event count, the test removes the trigger and calls `reloadAllAfterDatabaseChange`. It then checks that the runtime device name returns to the durable preimage. This is explicit reload recovery after a split failure; it does not establish rollback within the failed operation or an approved failure contract (`test/runtime_audit_t01c_m02_w2_device_name_failure_atomicity_test.dart:12-85`).

## Structural checks

- `git diff --check` passed.
- Evidence JSON parses and records the post-failure outcome as NOT_RUN.
