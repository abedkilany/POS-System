# M02-W2 continuation 151

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** authored behavioral candidates only. No test, analyzer, build, application, or Actions were run. Both axes remain NOT_RUN pending architect review; no acceptance is claimed.

## INV-025 calculation candidate

Added `AUD-T01C-M02-W2-INV-025-CAL-01` at `test/runtime_audit_w12_printing_test.dart:177-264`. The fixture persists 2.375 units, confirms that exact quantity in the expanded InventoryPage warehouse row and via an independent `warehouse_inventory` query, then invokes the indexed print action. The captured artifact is checked against a PDF built from the independently read fixture quantity. This is a candidate for the fractional quantity and output-format witness; it remains PARTIAL / NOT_RUN because the repository has no semantic PDF text reader.

## SET-012 physical read/write candidate

Added `AUD-T01C-M02-W2-SET-012-PH-02` at `test/runtime_audit_t01c_m02_w2_settings_printer_physical_test.dart:19-95`. It opens the Settings > Printers editor and saves through its UI action, then independently reads the authoritative `settings.store_profile_v5` row and compatibility `local_key_values.store_profile_v5` mirror. The exact sales-invoice format, printer ID, direct-print flag, and copy count are asserted in both durable rows. It remains PARTIAL / NOT_RUN pending review.

## Structural checks

- `git diff --check` passed.
- No runtime evidence was collected.
