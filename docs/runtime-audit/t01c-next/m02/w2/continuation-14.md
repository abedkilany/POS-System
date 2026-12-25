# M02-W2 continuation 14

**Prior head:** `0f04fd4c00c59edf63e60564f7a9b505fdf1f21a`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only structural CSV parsing and `git diff --check` were used.

## New PARTIAL candidate

`MFG-012.physical_reads_writes` is strengthened in `test/runtime_audit_w13_manufacturing_component_ui_test.dart:353-463`. After the selected-order print dialog is cancelled, the witness independently reads the exact finished order ID, status, and actual output quantity from `manufacturing_orders`, compares them with the fixture order, and builds a PDF artifact from that order to assert the `%PDF-` signature. This covers exact persisted source state and artifact generation while retaining existing no-movement/no-sync-change checks. Source refs: `lib/core/services/manufacturing_pdf_service.dart:113-155` and `lib/core/storage/sqlite/ventio_drift_database_methods_02.dart:470-508`.

The row locator is updated and remains `PARTIAL` / `NOT_RUN`. It does not assert platform print completion; that remains the separate `MFG-012.normal` blocker recorded in continuation-13.
