# M02 manufacturing lane review

Review base: `cd777be4f72ff52064c5c1b230ab7a16f04b9c5a`  
Scope: open M02 `MFG-*` rows in `requirements.csv` only. Static source review; no test, analyzer, build, application, or Action was run. No application source or central ledger was changed.

## Per-key review

| Requirement | Current status | Static evidence and review | Result |
| --- | --- | --- | --- |
| `MFG-001.retry_idempotency` | BLOCKED | `lib/data/app_store_manufacturing.dart:386-399, 425-441` creates a BOM id from the current microsecond timestamp and appends/syncs the new BOM. The source has no caller-supplied stable request identity. | Keep blocked pending an owner-approved replay identity or dispatch-boundary contract. Identical valid recipes do not prove replay. |
| `MFG-002.retry_idempotency` | PARTIAL | `test/runtime_audit_w13_manufacturing_test.dart:329-398` repeats an identical BOM update after reopening and checks one durable BOM, unchanged calculation snapshot, and a count of update events. The mutation source at `lib/data/app_store_manufacturing.dart:489-502, 534-542` creates new sync metadata and enqueues an update on each invocation; `_recordSyncChange` at `lib/data/app_store_persistence_sync_core_outbox.dart:98-145` generates a fresh envelope id each time. | Do not promote from this static witness alone: it does not establish an approved request identity, and the source enqueue path needs runtime/durable reconciliation with the test's single-event assertion. Existing calculation assertions (test lines 350-369) are helpful for the adjacent cost behavior, but are not additional replay evidence. |
| `MFG-005.retry_idempotency` | BLOCKED | `lib/data/app_store_manufacturing_order_lifecycle.dart:91-140` derives a new manufacturing order id and order number from the current microsecond timestamp on each call. No stable request identity is accepted. | Keep blocked pending an owner-approved replay identity or dispatch-boundary contract. Same BOM and quantity can be legitimate distinct orders. |
| `MFG-006.retry_idempotency` | PARTIAL | `test/runtime_audit_w13_manufacturing_test.dart:721-883` saves an open-order edit, reloads it, repeats the edit, and checks one order row/event before exercising concurrent edits. However `updateManufacturingOrder` at `lib/data/app_store_manufacturing_order_lifecycle.dart:40-68` creates new sync metadata and calls `_recordSyncChange` on each invocation; the outbox code generates a new envelope per invocation (`lib/data/app_store_persistence_sync_core_outbox.dart:98-145`). | Keep partial: test expectation is not enough to resolve whether repeated update intent should coalesce or persist multiple audit events, and the source does not use a stable retry key. |
| `MFG-006.failure_atomicity` | BLOCKED | `lib/data/app_store_manufacturing_order_lifecycle.dart:62-82` updates the in-memory order and enqueues sync before the SQLite transaction. Existing unrun failure witness `test/runtime_audit_w13_manufacturing_test.dart:885-936` injects an abort and expects memory and SQLite to remain at quantity 2. Static ordering contradicts the unchanged-cache assertion; sync state is also enqueued before the failure. | Confirmed implementation defect: SQLite rollback does not roll back the earlier in-memory assignment/outbox mutation. Keep blocked pending application fix or an owner-approved failure contract and a post-fix witness. Do not treat the unrun candidate as passing evidence. |

## Defects and decisions

### Implementation defect

`MFG-006.failure_atomicity`: the open-order update mutates `_manufacturingOrders` and sync state before the authoritative SQLite write. If that write fails, the code shown does not restore either projection. The existing witness asserts the desired unchanged outcome but is unrun and its expectation conflicts with the source ordering. Resolution requires an application change or an explicit owner contract; neither was made here.

### Owner decisions

`MFG-001.retry_idempotency` and `MFG-005.retry_idempotency`: the source has no stable create-request identity. A repeated request and a distinct intentional create can have the same field values, so field equality alone cannot establish duplicate intent. The owner must define the request identity or approved dispatch boundary before these keys can be closed.

`MFG-002.retry_idempotency` and `MFG-006.retry_idempotency`: repeated edits have no explicit retry token. The observed desired treatment of repeat sync events needs a contract; the unrun tests' event-count assertion does not settle it against the source path that enqueues a fresh envelope per call.

## Validation record

Only file/source inspection was performed. All referenced tests remain `NOT_RUN`. The M02 central ledger was not edited.
