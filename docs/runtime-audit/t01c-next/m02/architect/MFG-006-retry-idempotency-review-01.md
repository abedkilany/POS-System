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

## Disposition and next evidence

Retain `PARTIAL / TEST_ONLY`: the source route, fixture, and replay exist, but the current durable-event assertion is ahead of the route's persistence boundary. A future isolated witness must assert the repeated intent against an explicitly awaited supported sync persistence boundary and independently read the final durable order and events; it must distinguish in-memory queued commands from SQLite `sync_events`. No candidate was run or modified here. The one-event replay oracle is taken from the central triage, not inferred from the implementation.

