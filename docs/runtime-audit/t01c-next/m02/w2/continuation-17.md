# M02-W2 continuation 17

**Prior head:** `ad9490055a5c41d8d9c981504166622a3b096525`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only structural CSV parsing and `git diff --check` were used.

## Candidate review and new PARTIAL evidence

PRD-020's rejected supplier-price assertions match the service validation boundary and compare both memory and SQLite absence. INV-025's empty warehouse establishes the zero-stock input, valid generated PDF signature, and unchanged stock-movement count. Both remain candidate evidence for architect review; neither establishes platform print completion.

`INV-027.cross_module` is strengthened in `test/runtime_audit_w12_expiry_export_test.dart:24-175`. After the owning inventory UI exports its CSV, the test maps the CSV header and row and compares the exported product ID/name, warehouse ID, supplier lot, and quantity with its seeded fixture. Source report query: `lib/core/services/local_database_service_impl_01.dart:671-699`; artifact serialization: `lib/core/services/sql_result_export_service.dart:20-52`.

The `M02-remaining.csv` locator is updated; `INV-027.cross_module` remains `PARTIAL` / `NOT_RUN`. This is a static candidate, not acceptance.
