# Independent static review: W2 207c delta and W1 dffe candidate

No test, analyzer, build, app, or Actions were run. Every witness remains `NOT_RUN`.

## SET-004.failure_atomicity — W2 delta 207c9390 over d96cb6ab

The new assertions decode the durable `sync_events.payload_json` and `pending_sync_changes.payload_json`, require exactly one exchange-rate entry in each, and check its rate is `93000`. The prior test already captures the attempted profile and durable settings/mirror preimages, checks the separate outbox write survives the rejected profile settings insert, and reloads the old profile. The new rate assertion is source-consistent and narrows payload content. It strengthens the split-failure witness; it does not establish atomic rollback or compensation. Retain `PARTIAL` / `NOT_RUN`.

Refs: `test/runtime_audit_w14_store_currency_test.dart:1156-1190`; `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`; `lib/data/app_store_persistence_sync_core_dirty_writes.dart:463-479`; `lib/core/storage/sqlite/sync_sqlite_store.dart:86-145`.

## SEC-001.retry_idempotency — W1 dffe4d03

The candidate initializes an in-memory AppStore, performs initial admin setup, repeats the same fullName/username/password request, expects `StateError`, then compares live identity, user list, active user, and username cardinality. The source rejects a second call once a non-legacy user exists. The assertions therefore match the local no-duplicate behavior, but the second request is rejected rather than returning the first successful result, the fixture does not inspect durable state, and the source/API exposes no approved retry identity or response contract. Keep `MISSING` / `NOT_RUN`; this is not idempotent replay proof.

Refs: `lib/data/app_store_access_auth.dart:212-243,268-295`; W1 test at `test/runtime_audit_t01c_m02_w1_initial_admin_replay_test.dart:7-50`.
