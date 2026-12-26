# MFG-006.retry_idempotency — manager static review

- Owner: M02 manager (unlaned direct assignment)
- Source revision reviewed: `0d94d3dd2004a11c8c8b7d2227c336b7c0d1510d`; implementation and existing test are unchanged from the linked baseline evidence.
- Previous status/category: `PARTIAL / TEST_ONLY`.
- Proposed status/category: `PARTIAL / TEST_ONLY` (`NOT_RUN`). No static acceptance proposed.
- Central gap-triage reason: `W13_MANUFACTURING_EDIT_QUEUE_NOT_FLUSHED`; the existing SQLite event assertion assumes the owner route flushes its queued update.

## Evidence

- Owner route: `lib/features/inventory/manufacturing_page_methods_03.dart:211` delegates the open-order edit to `updateManufacturingOrder`; the bounded implementation is `lib/data/app_store_manufacturing_order_lifecycle.dart:62-85`.
- That implementation updates the live order projection and calls `_recordSyncChange` before its durable order transaction (`:62-82`). The SQLite-authoritative branch returns after the row transaction and does not call `_saveDirty(sync: true)` (`:69-85`).
- `_recordSyncChange` appends to in-memory `_syncChanges` and `_sqliteDirtySyncChanges` (`lib/data/app_store_persistence_sync_core_outbox.dart:153-159`). SQLite event insertion is performed by the dirty-write path (`lib/data/app_store_persistence_sync_core_dirty_writes.dart:468`), which this owner route does not reach before returning.
- Existing scoped witness/fixture: `test/runtime_audit_w13_manufacturing_test.dart:893-966`; it edits a started order, checks persisted `bom_id`, quantity, and notes, reloads the store, repeats the same edit, then queries `sync_events` immediately and expects 2 rows at `:961-966`.
- Static dataflow shows that the immediate durable outbox query is not a valid witness for the newly queued SQLite-path retry: the owner method does not flush that queue before the query. The test's cache and business-row assertions do not prove durable retry-event idempotency.
- Existing test file SHA-256: `dfbdcb4da4a7e16d37ac0e646a86c71f4c2d0d82bc7e22f4744df562830b5326`.
- Added isolated, unexecuted candidate `test/runtime_audit_t01c_m02_manager_mfg006_retry_idempotency_test.dart:11-105`; full-file SHA-256: `fbf913957e6ce31fc2722cbc2806b5e85ff19f08fec1697ac22cea69ee620f8b`. It seeds products/BOM/warehouses and starts one order, then sends the same owner-method edit twice (`:18-84`). It reads the authoritative SQLite order row and asserts BOM/quantity/notes, then asserts one observable in-memory update command with the same payload (`:86-103`). The command assertion follows the SQLite route's actual observable boundary; it deliberately does not query `sync_events` as if `_saveDirty(sync: true)` ran.

## Disposition and next evidence

Retain `PARTIAL / TEST_ONLY`: the existing test's durable-event assertion is ahead of the route's persistence boundary. The new candidate separately checks the durable order and the in-memory queue exposed by the owning route, using the central one-command replay oracle. It remains unrun; current source calls `_recordSyncChange` once per replay and therefore does not statically demonstrate one queued command. No acceptance is proposed. The oracle is taken from the central triage, not inferred from the implementation.

