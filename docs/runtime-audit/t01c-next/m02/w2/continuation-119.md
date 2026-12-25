# M02-W2 continuation 119

**Prior head:** `edf070d7c3f34af47dab18433d07e2253ef35af3`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** failure witness strengthened and source-reviewed; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-009.failure_atomicity` remains MISSING / NOT_RUN.

## SET-009 direct mirror postimage on write failure

The candidate injects rejection of the `settings` insert for `app_identity_v1` after `updateDeviceName` changes `_appIdentity` (`lib/data/app_store_identity_users.dart:64-90`). It now captures the independent local_key_values identity preimage and, after the injected failure, checks both the settings row and local_key_values row still equal their respective preimages, while the cached device name is the attempted value and the durable app_identity update-event count is unchanged (`test/runtime_audit_t01c_m02_w2_device_name_failure_atomicity_test.dart:12-87`). The event is recorded only after `LocalDatabaseService.setString` returns; the scalar writer updates its mirror after the typed save (`lib/core/services/local_database_service_impl_03.dart:79-113`).

This expands the observed split across cache, typed durable row, compatibility mirror and event cardinality. It is still a failure-divergence finding, not rollback/compensation evidence. Keep MISSING / NOT_RUN pending approved behavior.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully; existing claim retained with stronger test content.
