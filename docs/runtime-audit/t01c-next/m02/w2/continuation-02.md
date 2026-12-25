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
