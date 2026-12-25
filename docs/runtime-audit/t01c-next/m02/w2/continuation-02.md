# M02-W2 continuation 02

**Branch:** `audit/t01c/next/m02-w2`  
**Base:** `163d964d3bed19ce13aacba0e2def5c6d3708f23`  
**Model request:** `gpt-6-luna` / `high`; the agent runtime did not expose an independent configuration receipt.  
**Execution:** all candidates remain `NOT_RUN`.

## SET-009.failure_atomicity

Added `test/runtime_audit_t01c_m02_w2_device_name_failure_atomicity_test.dart`. It injects a SQLite rejection on the `app_identity_v1` settings insert and compares the cached identity, the durable `settings` row, and the `app_identity` sync-event count. The candidate expects the cache to advance while persistence fails before sync enqueue. That records a non-atomic failure outcome; it is not a passing atomicity witness. Keep the requirement open until the owner behavior is fixed or an approved failure contract is independently witnessed.

Source order: `lib/data/app_store_identity_users.dart:73-90` assigns `_appIdentity` before awaiting `LocalDatabaseService.setString`, and only records the sync event after the write returns.

## SET-012.retry_idempotency

Reviewed the saved repeated print-profile candidate in `test/runtime_audit_t01c_m02_w2_print_settings_retry_test.dart`. It repeats the same configured profile, reads the durable profile and sync events, and observes two update events for one logical value. Strengthened it to inspect the payload in both events. This characterizes duplicate side effects and does not establish idempotency; keep `SET-012.retry_idempotency` open pending an approved replay contract or a behavior change.

Source order: `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357` records a `store_profile` update for each call before `_saveDirty`; the current witness observes two persisted update events.

## SEC-014 testability blocker

The indexed suspended-client status action is not controllable through an existing deterministic test seam. `lib/features/security/login_gate_page_methods_01.dart:67-90` directly awaits `UnifiedSyncFactory.activeEngine(widget.store).syncNow()`. `lib/core/sync_unified/unified_auto_sync_controller.dart:121-132` chooses and constructs a LAN service or direct adapter from the persisted identity; `activeEngine` has no injectable engine/transport parameter. Without changing application code or using a live transport, a behavioral test cannot deterministically exercise the resume, still-suspended, and transport-failure outcomes. No test was added and no SEC-014 row was closed.

## Review scope

The W2 `SET-001.concurrency` candidate was strengthened to query the raw SQLite `local_key_values` row directly in addition to checking the reloaded runtime identity. The witness remains `NOT_RUN` and awaits independent architect review. The pre-existing W2 evidence manifest had an extra `}` at line 153; it was removed so the manifest parses as JSON.

## SET-015 negative-cash policy candidates

Added `test/runtime_audit_t01c_m02_w2_negative_cash_replay_failure_test.dart` for `SET-015.retry_idempotency` and `SET-015.failure_atomicity`. Replaying the same profile value writes two durable `store_profile` events with matching policy payloads, so the current behavior is not idempotent. Rejecting the `store_profile_v5` settings insert leaves the AppStore cache changed while the durable profile row is unchanged. Both observations keep their respective requirements open; they do not prove successful idempotency or failure atomicity. No owner replay or failure contract is present in the reviewed lane materials.

The common source path is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`: `updateStoreProfile` assigns the normalized cache, records an update event on every call, and then awaits `_saveDirty`. The existing profile write implementation also clears in-memory dirty queues before awaited persistence (`lib/data/app_store_persistence_sync_core_dirty_writes.dart:438-477`), so the injected failure can expose a cache/storage split.

## SEC-006 / SEC-009 delete failure candidates

Added two deterministic SQLite-trigger candidates in `test/runtime_audit_w16_security_accounts_test.dart`. The user candidate rejects the typed `app_users.deleted_at` update; the role candidate rejects the corresponding `user_roles.deleted_at` update. Each action first removes its entity from the AppStore cache and stages a delete sync intent, then the injected failure aborts the durable soft-delete. The test compares the absent cache entity with the still-present SQLite row and confirms no durable delete intent was written. These are observed failure-divergence candidates, not successful atomicity witnesses. Both requirements remain open pending an application rollback/compensation change or an owner-approved failure contract.

Exact source order: user delete in `lib/data/app_store_identity_users_credentials_persistence.dart:193-215`; role delete in `lib/data/app_store_identity_users_authentication.dart:451-469`; shared sequential persistence in `lib/data/app_store_identity_users.dart:631-639`; typed-row soft-delete in `lib/core/storage/sqlite/business_sqlite_store_sql_helpers.dart:230-275`. Cache removal and sync staging precede persistence, and the local delete methods do not restore either on a thrown save.

## SET-012 failure atomicity

Added `AUD-T01C-M02-W2-SET-012-FA-01` to the saved print-profile candidate file. A trigger rejects the `store_profile_v5` settings insert after `updateStoreProfile` changes the cached print profile. The candidate compares that changed cache with the unchanged durable profile and unchanged durable event count. It records failure divergence and keeps `SET-012.failure_atomicity` open. The source order is `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`; no rollback path was found in the reviewed owner method.

## AUX-061 bootstrap invalidation

Added `AUD-T01C-M02-W2-AUX-061-FA-01` to the existing incomplete-bootstrap fixture. A trigger rejects the second session-key clear (`remember_login_v1`) after `active_user_v1` has been cleared. The runtime flags are invalidated while the durable flags are split. This is a negative partial-write result; keep `AUX-061.failure_atomicity` open. Exact source order is `lib/data/app_store_startup_migrations.dart:55-69`.

For `AUX-061.sync`, the startup candidate now directly reads both session-key rows and compares `sync_events` plus `pending_sync_changes` before and after successful local invalidation. Both session keys clear and neither sync table changes. The startup branch at `lib/data/app_store_startup_migrations.dart:55-69` only writes `active_user_v1` and `remember_login_v1`; it does not invoke a sync owner or define a receiving application/ACK. This leaves the sync requirement unresolved until its applicability or normative payload contract is established. The no-event/no-pending-change observation is not an acceptance claim.
