# M02-W3 Remaining Technical Dispositions

These entries are source-specific dispositions, not acceptance claims. The
`MFG-007.invalid_boundary` row has a new behavioral candidate in this branch;
all executions remain `NOT_RUN`. Review against the latest central
`M02-remaining.csv` before using this file as a checkpoint.

| Requirement | Technical disposition and source reference |
| --- | --- |
| `SEC-001.retry_idempotency` | Initial setup is intentionally one-shot: `StoreBootstrapService.completeInitialAdminSetup` throws once any non-legacy active user exists (`lib/core/services/store_bootstrap_service.dart:16-54`). A second call can only prove rejection, not replay-safe success semantics. |
| `SEC-001.concurrency` | No setup mutex or durable compare-and-set protects the active-user precheck (`store_bootstrap_service.dart:35-54`); identity is written before the later user transaction (`:62-96`). The observable winner/loser contract for simultaneous first setup is undefined here. |
| `SEC-001.failure_atomicity` | Host identity is persisted before the SQLite transaction begins (`store_bootstrap_service.dart:62-96`). A durable user-write failure can leave a host identity without the initial admin; repairing that ordering requires application-code changes. |
| `SEC-005.retry_idempotency` | `addOrUpdateUser` has a stable row ID but each replay refreshes `updatedAt`, records another sync change and audit entry (`lib/data/app_store_identity_users_credentials_persistence.dart:62-180`). No request identity or replay policy defines whether those side effects should coalesce. |
| `SEC-007.retry_idempotency` | Replaying a role write with the same ID switches from `create` to `update` and records a fresh sync envelope/audit action (`lib/data/app_store_identity_users_authentication.dart:392-445`; `lib/data/app_store_persistence_sync_core_outbox.dart:92-145`). No approved replay policy says whether the second envelope is allowed. |
| `SEC-008.retry_idempotency` | Role edits use the same update path and emit a new sync envelope on every call (`app_store_identity_users_authentication.dart:392-445`; `app_store_persistence_sync_core_outbox.dart:92-145`). Stable entity ID alone does not specify duplicate-event semantics. |
| `SEC-012.retry_idempotency` | Change-password POST includes only bearer token and current/new password, with no idempotency key or request ID (`lib/core/services/account_auth_service.dart:487-509`). Remote replay semantics are not available in this repository contract. |
| `SEC-012.concurrency` | The same endpoint has no client-side lock or operation identity (`account_auth_service.dart:487-509`); concurrent remote password-change ordering and token rotation require a server contract. |
| `BAR-001.calculation` | Scanner detection trims `rawValue`, plays feedback and returns the string (`lib/features/barcode/barcode_scanner_page.dart:84-96`); this indexed operation computes no amount or quantity. |
| `BAR-001.physical_reads_writes` | The scanner callback itself has no persistence call (`barcode_scanner_page.dart:84-96`). Storage effects depend on caller routes; the scanner controller is constructed internally without a capture injection seam (`:42-65`). |
| `INV-002.sync` | `setSaleWarehouseId` persists only a scoped local scalar and notifies listeners (`lib/data/app_store_core_loading.dart:552-560`); it emits no sync envelope or ACK. |
| `INV-008.retry_idempotency` | Each `adjustExpiryBatchStock` invocation creates an operation ID from current microseconds and batch ID (`lib/data/app_store_inventory_count_reversal_batches.dart:366-414`), so the caller cannot replay the same stable identity. |
| `INV-009.retry_idempotency` | The applicable expiry adjustment path likewise regenerates its operation identity per call (`app_store_inventory_count_reversal_batches.dart:366-414`); no stable replay key is accepted by the API. |
| `AUX-015.reversal` | Cost repair reconstructs product valuation from batches and posts revaluation work, but exposes no operation ID or compensating API (`lib/features/maintenance/product_cost_repair_service.dart:47-176`). No reversal contract is defined for an already committed repair. |
| `AUX-015.sync` | Repair directly upserts `products_v4` rows and marks `syncStatus` pending (`product_cost_repair_service.dart:88-132`), without writing a pending sync envelope on this service path. Establishing an exact sync payload requires application-code changes or an explicit contract elsewhere. |
| `AUX-080.failure_atomicity` | Legacy-secret migration performs separate secure-storage writes and then rewrites the local JSON, with a broad catch and no rollback (`lib/core/services/account_auth_service.dart:246-275`). An injected write failure can leave mixed storage state. |
| `AUX-080.reversal` | Migration removes token fields after copying them but has no reverse operation or transaction spanning secure storage and SQLite (`account_auth_service.dart:246-275`). No compensation policy is available. |
| `MFG-007.invalid_boundary` | Candidate added in `test/runtime_audit_w13_manufacturing_test.dart`: deleting a missing order checks unchanged durable active-order count, cached IDs and absence of an exact-target sync event. Source no-op guard is `lib/data/app_store_manufacturing.dart:621-624`. Execution remains `NOT_RUN`. |

