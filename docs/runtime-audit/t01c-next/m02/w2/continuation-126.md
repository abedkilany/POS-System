# M02-W2 continuation 126

**Prior head:** `c799367d3942b7c09437fcaaf31b28d46dd19840`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** failure witness strengthened and source-reviewed; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-012.failure_atomicity` remains MISSING / NOT_RUN.

## SET-012 profile mirror plus outbox failure postimage

The candidate injects failure at the `store_profile_v5` settings insert after updating print settings. It now captures both settings and local_key_values profile preimages and confirms both rows remain unchanged after the failed update. Alongside that, the existing witness observes the changed in-memory profile, one durable `store_profile` sync event with the attempted printer/copies payload, and its pending_sync_changes/sync_queue postimages (`test/runtime_audit_t01c_m02_w2_print_settings_retry_test.dart:102-220`).

This further specifies the failure divergence across cache, both profile stores and sync outbox. It is not a passing atomicity result; keep MISSING / NOT_RUN pending an approved rollback/compensation contract.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
