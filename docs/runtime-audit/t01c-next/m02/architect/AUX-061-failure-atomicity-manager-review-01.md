# AUX-061.failure_atomicity — manager review 01

- **Central row:** `MISSING / NOT_RUN` at `46eeb4aa84c3c2d4e806afa9fc6f23bf32cb053e`.
- **Manager disposition:** `PARTIAL / IMPLEMENTATION_DEFECT` suspected-source proposal; not an acceptance proposal.
- **Execution:** `NOT_RUN`; no test, analyzer, build, app, runtime, or Actions execution occurred. Central ledger remains unchanged.

## Exact route and invariant conflict

The indexed startup condition and clear operation are in `lib/data/app_store_startup_migrations.dart:48-70`. For an incomplete Direct client bootstrap with a remembered active user, the route clears `_activeUser` and `_rememberLogin`, then separately awaits writes to `active_user_v1` and `remember_login_v1`. No shared transaction or compensation appears in this path.

W2 test revision `839f651c7ce39d6ff3f41beb96dd2e349ef0c385`; file `test/runtime_audit_t01c_m02_w2_incomplete_bootstrap_retry_test.dart`; selector `AUD-T01C-M02-W2-AUX-061-FA-01 failed session invalidation leaves durable flags split`; lines `191-255`; SHA-256 `ca3842b58d9e5a5a40a62c3cf24a761700546b93977fcbb0c33d9efd22a20f76`.

The isolated validated SQLite fixture sets the remembered owner and incomplete Direct bootstrap, then rejects the second `remember_login_v1` write. The unrun candidate expects the runtime flags cleared, durable/mirror `active_user_v1` empty but `remember_login_v1` still `true`, and unchanged `sync_events`, `pending_sync_changes`, and `sync_queue` counts. The source ordering plus exact deterministic failure seam supports a suspected split-state defect; the predicted postimage is not an observed result.

## Scope and next action

This covers only the second-write failure during this startup invalidation route. Preserve the defect proposal and future remediation dependency: an authorized transaction or recoverable all-or-nothing clear mechanism. `AUX-061.sync` remains a separate unresolved axis. No production code or central ledger was changed.
