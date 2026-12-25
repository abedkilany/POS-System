# M02-W2 continuation 120

**Prior head:** `b54e869b3462d292cda70bead4106f08ac5ec91d`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** failure witness strengthened and source-reviewed; structural checks only. No test, analyzer, build, application, or runtime execution. `AUX-061.failure_atomicity` remains MISSING / NOT_RUN.

## AUX-061 dual-row failure postimage

The candidate rejects the second `remember_login_v1` settings insert during startup invalidation. It now directly reads both `settings` and `local_key_values` for `active_user_v1` and `remember_login_v1`: the first key is empty in both stores, while the second remains `true` in both. Runtime flags are both invalidated, and sync-event/pending-change counts are unchanged (`test/runtime_audit_t01c_m02_w2_incomplete_bootstrap_retry_test.dart:182-247`). Startup clears the two scalar keys sequentially (`lib/data/app_store_startup_migrations.dart:59-69`); scalar persistence updates the compatibility mirror after the typed save (`lib/core/services/local_database_service_impl_03.dart:79-113`).

This is a more complete negative split-state postimage, not atomicity or compensation proof. Keep MISSING / NOT_RUN pending approved failure behavior.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully; candidate recorded without acceptance.
