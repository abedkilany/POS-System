# M02-W1 Priority A residual blockers — batch 004

- Central ledger reviewed: `bdc5016d2a7b0d2ca4bc3f6ee958440aebfc8bf1`
- Existing W1 branch: `audit/t01c/next/m02/w1`
- Purpose: record the named dependency that prevents each remaining W1 residual route from supporting a manager-eligible closure proposal.
- Execution: `NOT_RUN`; no production source or central ledger change.

The W1 source/test traces identify existing candidates for most routes, but none can be proposed for central acceptance from current static evidence: candidates are unexecuted, expose a split/duplicate outcome, rely on unresolved replay policy, or stop below the indexed caller. The one further witness improvement is the Phase 4 service-level rollback candidate documented in [AUX-063-failure-atomicity-scoped-witness-review.md](AUX-063-failure-atomicity-scoped-witness-review.md); it remains `PARTIAL` because the startup caller is gated out of the disposable test fixture.

## Shared store-profile persistence route

**Keys:** `SET-003.failure_atomicity`, `SET-006.failure_atomicity`, `SET-020.failure_atomicity` (`PARTIAL / UNRESOLVED`).

**Evidence:** each indexed settings action delegates to `updateStoreProfile`; see the per-key route references in [batch 003](W1-unresolved-static-trace-batch-003.md). `updateStoreProfile` updates `_storeProfile` and `_syncChanges` before awaiting `_saveDirty` at `lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`. The W14 failure test is `test/runtime_audit_w14_store_currency_test.dart:855-923`; its no-change assertions conflict with that visible source order, and it calls the shared writer rather than each UI action.

**Dependency:** manager/architect resolution of the unexecuted witness/source contradiction, then (if the required invariant is rollback/consistency) authorization and implementation of a transactional write or explicit cache/outbox restore. A later exact-route witness must cover the named branch edit, currency update, and branch create action. Until then none is eligible for acceptance.

## Local cache-before-save persistence routes

**Keys:** `PRD-016.failure_atomicity`, `INV-001.failure_atomicity`, `INV-011.failure_atomicity`, `INV-012.failure_atomicity` (`PARTIAL / UNRESOLVED`).

**Evidence:** each existing focused candidate injects a SQLite write failure and independently compares cached state with durable rows; see exact owner/test paths in batch 003. The relevant source mutates cache and/or the in-memory sync queue before awaiting persistence: product override `lib/data/app_store_pricing_costing.dart:520-559`; warehouse create `lib/data/app_store_warehouse_cash.dart:14-59`; correction review `lib/data/app_store_inventory_count_reversal_batches.dart:248-285`; count-session creation `lib/data/app_store_inventory.dart:22-63`.

**Dependency:** an authorized consistency-preserving application change (stage state until commit, transactional rollback, or an approved recovery contract), followed by a durable cache/outbox witness for the failure stage. Current candidates document the split; none proves an all-or-none failure outcome or an approved compensation.

## Remote/local registration and recovery boundaries

**Keys:** `SEC-011.failure_atomicity`, `SEC-013.failure_atomicity` (`PARTIAL / UNRESOLVED`).

**Evidence:** remote result precedes local identity/owner writes in `lib/features/security/login_gate_page_methods_01.dart:95-296` and `lib/data/app_store_access_auth.dart:298-421` (SEC-011), and `lib/features/security/login_gate_page_methods_02.dart:189-224` plus `lib/core/services/account_auth_service.dart:395-413` (SEC-013). Existing SQLite-trigger candidates compare live identity/cache/owner against settings/mirrors and direct owner rows. The W1 traces describe a durable cross-boundary split after remote success.

**Dependency:** owner-approved recovery/compensation rules for remote success followed by local persistence failure, and a supported isolated control-plane seam that can observe and clean up the remote result. Without those, a local-only SQLite trigger cannot certify a cross-boundary atomicity outcome.

## Replay identity and behavior contracts

**Keys:** `SEC-010.retry_idempotency`, `SEC-011.retry_idempotency` (`MISSING / UNRESOLVED`), `PRD-015.retry_idempotency` (`PARTIAL / UNRESOLVED`).

**Evidence:** password reset posts to the control plane without a request identity (`lib/core/services/account_auth_service.dart:456-474`); owner recovery has no replay token and rewrites credential/identity timestamps (`lib/data/app_store_access_auth.dart:298-413`); bulk price adjustment creates a new timestamp-derived batch and computes from the current price (`lib/data/app_store_pricing_costing.dart:308-470`). Existing local/mock candidates characterize one route call or local repeat effects, but do not distinguish transport retry from a second intended operation.

**Dependency:** owner-defined stable retry identity and replay result for each operation (including reset-code, owner recovery, and repeated price-adjust intent), plus any supported remote service observability. Equal payloads/fields alone do not supply the contract. No acceptance proposal is eligible until that policy is recorded.

## Concurrency routes

**Keys:** `BAR-004.concurrency` (`MISSING / UNRESOLVED`), `INV-012.concurrency` (`PARTIAL / UNRESOLVED`).

**Evidence:** barcode handlers in `lib/features/products/products_page_methods_03.dart:85-105`, `lib/features/products/products_page_components_04.dart:15-33`, and `lib/features/purchases/purchases_page_dialog_actions_01.dart:195-217` use route-local or currently persisted values and do not reserve uncommitted barcodes. Existing `test/runtime_audit_security_barcode_test.dart:434-455` tests a single generation, not overlap. Inventory count creation checks for an active count before awaited stock reads, and the method appends after the reads (`lib/data/app_store_inventory.dart:22-63`). Existing `test/runtime_audit_t01c_m02_w1_inventory_count_single_open_test.dart:30-66` covers sequential duplicate rejection, while `test/runtime_audit_t01c_m02_w1_inventory_count_concurrent_create_test.dart:12-70` covers overlapping AppStore calls and compares both memory and SQLite cardinality.

**Dependency:** barcode needs a deterministic injectable generator/clock or shared reservation plus a defined uniqueness boundary. Inventory count needs a reservation/transaction at the owner method boundary if single-open is required under overlap. The existing inventory candidate demonstrates two open sessions in its unexecuted expected failure case; it cannot support acceptance of concurrency safety. A production reservation/unique invariant is required before closure.

## Phase 4 startup route

**Keys:** `AUX-063.normal`, `.physical_reads_writes`, `.cross_module`, `.failure_atomicity`, `.sync` (`PARTIAL / UNRESOLVED`).

**Evidence:** existing service-level candidates inspect cutovers and direct durable tables in `test/unified_batch_phase4_test.dart`; the expanded late-pair rollback assertions are in `test/runtime_audit_t01c_m02_w1_phase4_late_invalid_pair_rollback_test.dart`. `AppStore.initialize` reaches Phase 4 only when `!kIsWeb && LocalDatabaseService.isSqliteAuthoritative && !LocalDatabaseService.isSqliteDatabaseForTesting` at `lib/data/app_store_startup_migrations.dart:73-78`. The supported fixture helper sets the test flag true at `lib/core/services/local_database_service_impl_01.dart:56-64`, so it cannot exercise the indexed startup route. After service success the caller also writes the costing setting at lines 89-93 and handles a blocked failure at lines 94-100.

**Dependency:** a supported disposable non-test SQLite startup harness or a later authorized startup seam. `AUX-063.sync` additionally needs an owner-defined receiver/event/ACK requirement (or explicit local-only boundary). The service-level rollback candidate can strengthen the service component but cannot cover startup gating, caller costing persistence, or startup blocked behavior.

## W1 manager action

All keys above retain their central status and `NOT_RUN`. No central acceptance proposal is eligible from this static pass. Further closure work depends on the named owner decisions, a supported isolated startup/control-plane seam, or authorized production changes; the records above preserve exact evidence and prevent the current unexecuted candidates from being counted as passing behavior.
