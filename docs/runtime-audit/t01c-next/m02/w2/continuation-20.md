# M02-W2 continuation 20

**Prior head:** `e4706c7b03feb04227a6124dfb92fb1cacbcd4c4`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only structural CSV parsing and `git diff --check` were used.

## New PARTIAL candidate

`INV-016.failure_atomicity` now injects an SQLite trigger failure at the final inventory-count audit insert in `test/runtime_audit_w12_counts_transfers_test.dart:686-817`. The failure occurs after reversal writes have begun inside the `sqliteDb.transaction` owned by `lib/data/app_store_inventory_count_reversal_batches.dart:27-198`. The witness checks the in-memory and durable count remain approved, the reversal journal link remains empty, warehouse quantity stays at the pre-reversal value, and no reversal movement, new count sync event, or reversal audit row remains.

The W2 row locator is updated and remains `PARTIAL` / `NOT_RUN`. This is a failure-path rollback candidate for independent review; no acceptance is claimed.
