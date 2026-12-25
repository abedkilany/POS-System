# M02-W2 continuation 30

**Prior head:** `87be8b203ff878fcacb0a95a935bc5a6bd3636d0`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only source inspection, structural CSV parsing, and `git diff --check` were used.

## SET-012.physical_reads_writes remains PARTIAL

The printer settings dialog returns a `PrintSettings` value and saves it through `store.runtime.updateStoreProfile` (`lib/features/settings/settings_printer.dart:74-202`). The owner serializes `store_profile_v5` into the dirty-write path (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-358, lib/data/app_store_persistence_sync_core_dirty_writes.dart:438-444`). Its physical store is the `local_key_values` table (`lib/core/storage/sqlite/ventio_drift_database_methods_01.dart:44-50`) and the business store helper writes the key/value with an upsert (`lib/core/storage/sqlite/business_sqlite_store_sql_helpers.dart:381-394`). The consumer reads the selected document settings to resolve format, printer, direct-print and copies (`lib/core/services/print_service.dart:27-59`).

`test/runtime_audit_w15_device_policy_test.dart:235-254` updates the profile, reloads the AppStore, and verifies `PrintService.resolveSelection` uses the expected invoice configuration. That is a useful local persistence/consumer candidate, but it does not directly query `local_key_values` to independently compare the serialized `store_profile_v5` row. The row remains `PARTIAL` / `NOT_RUN`; the missing physical-read axis is an exact SQLite row read and decoded assertion tied to this printer-settings change. No printer platform job or external print output is inferred.
