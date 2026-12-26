# M02-W3 implementation-defect hypothesis review — 2026-12-26

Static source and candidate review only. No tests, analyzer, build, app, or Actions were run. Each item remains `PARTIAL / NOT_RUN`; these are source-backed hypotheses and remediation proposals, not runtime failures or central acceptance.

Production source revision inspected: `02b8cef554d2caf26b485b6813e366963d97ee49`. The central `after_status` and provisional classifications are from reconciliation `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.

## SET-018.failure_atomicity

- **Evidence:** `lib/core/services/barcode_feedback_service.dart:71-78` awaits sound, vibration, and volume persistence as three separate writes. The existing unrun candidate `test/runtime_audit_settings_test.dart:215-267` injects failure at vibration and reads all three durable settings and service-loaded values. Independent W3 review is recorded in `SET-018-failure-atomicity-review.md`.
- **Concern / invariant:** A failed grouped preference save can leave the first setting changed while the failed and unattempted settings retain old values. A rejected save should leave one coherent preimage, or the contract must explicitly expose a partial result; the current `Future<void>` API does neither.
- **Minimal proposal:** Add a grouped persistence operation that writes the three keys in one SQLite transaction and updates compatibility/in-memory mirrors only after commit. If a platform backend cannot transact, report the partial state and retain a retryable recovery record rather than returning as though a grouped save completed.
- **Focused future witness:** Inject a failure at the second database write through `BarcodeFeedbackService.saveSettings`; assert the durable three-key set and both read paths are entirely old, then verify a retry commits all three values. Record the expected mirror behavior as part of the oracle.

## SEC-001.failure_atomicity

- **Evidence:** `lib/core/services/store_bootstrap_service.dart:62-127` calls identity setup before the later user/role transaction. The source update path is `lib/data/app_store_identity_users.dart:333-346`; candidate assertions are described by W3's `SEC-001-bootstrap-failure-review.md` and the W2 test at `4cec6035c0abbbf4ab051336309a711c424b2c1d:test/runtime_audit_t01c_m02_w2_initial_bootstrap_failure_atomicity_test.dart:12-62`.
- **Concern / invariant:** A user-row failure leaves durable Host identity but no initial administrator and no active session. Setup should either publish the entire usable bootstrap or expose a durable, recoverable pending-bootstrap state; an unusable half-bootstrap must not be indistinguishable from completed setup.
- **Minimal proposal:** Before changing code, obtain the owner decision on recovery semantics. Then make setup idempotently resumable with a durable pending marker and a single completion transition, or transactionally undo the provisional identity if that is the approved policy. Avoid deleting a valid Host identity without that decision.
- **Focused future witness:** Inject failure at the admin-row write, then assert SQLite identity, compatibility mirrors, transport state, roles/users, active session, and pending marker. Retry the exact setup and assert a single usable administrator and a consistent final state.

## INV-014.failure_atomicity

- **Evidence:** `lib/data/app_store_inventory.dart:113-148` mutates the session projection before `_saveDirty`; the existing success/concurrency witness is `test/runtime_audit_w12_counts_transfers_test.dart:224-325`. The specific unrun failure witness is `test/runtime_audit_t01c_m02_w3_inventory_count_reset_failure_atomicity_test.dart:12-83`: it starts with counted quantity 5, injects an `inventory_counts` update abort, then expects the visible line reset while the independently read SQLite row remains counted at 5.
- **Concern / invariant:** A failed reset write leaves the UI projection at reset while durable SQLite still carries the prior count; the dirty recovery staging/removal behavior is not observed by this candidate.
- **Minimal proposal:** Build the reset postimage without publishing it, commit the SQLite row and recovery state, then update `_inventoryCounts`; on rollback, preserve the original projection and retryable dirty data.
- **Focused future witness:** Keep the injected row-update failure; assert projection and SQLite both retain counted quantity 5, and query the exact dirty recovery row. Remove the trigger and retry; assert both projections become uncounted exactly once.

## INV-017.failure_atomicity

- **Evidence:** `lib/data/app_store_inventory_count_reversal_batches.dart:225-246`; `lib/data/app_store_persistence_sync_core_dirty_writes.dart:391-398`; candidate `test/runtime_audit_w12_counts_transfers_test.dart:1388-1437`. The unrun case aborts the cancellation row write and observes durable status `open` while the in-memory status is `cancelled`.
- **Concern / invariant:** Cancellation mutates the visible count session and removes dirty payload before the SQLite write; failure leaves the active projection cancelled while durable state is still open, with recovery state potentially lost.
- **Minimal proposal:** Stage the cancellation and dirty payload; commit the durable status/outbox update first, then publish the in-memory cancellation and retire recovery data. On error keep the open session and a retryable payload.
- **Focused future witness:** Inject cancellation write failure and assert in-memory plus durable status remain open and the dirty payload remains available. Retry after removing the trigger, then assert both statuses cancelled and exactly one durable cancellation event.

## AUX-080.failure_atomicity

- **Evidence:** `lib/core/services/account_auth_service.dart:246-275` launches three secure-store writes before removing legacy JSON fields. `lib/core/services/local_database_service_impl_01.dart:329-345` updates the in-process mirror before awaiting platform storage. Existing W3 independent review is `AUX-080-failure-review.md`; candidate range is `test/runtime_audit_w16_security_accounts_test.dart:818-895`.
- **Concern / invariant:** If any platform write rejects, JSON retains all legacy values while some secure values may already be written; the failed value may also remain visible in the in-process mirror. Repeated migration must neither lose a secret nor expose contradictory reads as complete migration.
- **Minimal proposal:** Keep legacy JSON until all values are durably copied, store a migration-progress marker, and make retry idempotent. Update secure mirrors only after each platform write succeeds; after failure report pending migration without sanitizing the source.
- **Focused future witness:** Fail each secure key in turn and assert the exact legacy JSON, platform map, in-process mirror, and progress marker. Retry the same migration and assert all final secure values match and the legacy source is sanitized only after full success.

## Disposition

These reviews refine five suspected defects with concrete invariants and future witnesses. They do not change any central status or category and do not authorize production edits. For `SEC-001`, owner-approved recovery semantics remain a prerequisite to choosing rollback versus resumable setup.
