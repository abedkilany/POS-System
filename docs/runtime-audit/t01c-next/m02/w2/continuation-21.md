# M02-W2 continuation 21

**Prior head:** `1e599314d3f8e5b8ed842d5a29d04d2c5c75c7b9`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only structural CSV parsing and `git diff --check` were used.

## Transaction boundary review and new PARTIAL candidate

The failure injection for `INV-016.failure_atomicity` is within the owner transaction: `sqliteDb.transaction` encloses movement reversal writes, accounting reversal, count-row update, and the audit insert at `lib/data/app_store_inventory_count_reversal_batches.dart:35-201`. The in-memory count replacement and `_saveDirty` run after the transaction at `:203-216`. The test checks unchanged pre-transaction memory/durable state and transaction-written stock/movement/sync/audit rows after the injected abort; it does not claim rollback of post-transaction work that never ran.

For the distinct `INV-016.sync` axis, the same test now reads the exact persisted reversal movement and its `stock_movement` sync event, compares the reversal link and quantity in the serialized payload, and locates the `inventory_count` event whose payload status is `reversed`. Source event creation: `lib/core/services/stock_transaction_service_methods_02.dart:105-136`; count save/source sequence: `lib/data/app_store_inventory_count_reversal_batches.dart:151-216`.

Both rows remain `PARTIAL` / `NOT_RUN`; no acceptance is claimed.
