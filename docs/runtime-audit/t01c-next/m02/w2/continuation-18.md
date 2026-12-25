# M02-W2 continuation 18

**Prior head:** `a09c38d5b17394d85d63d311f1ed5864ce65d51d`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only structural CSV parsing and `git diff --check` were used.

## New PARTIAL candidate

`INV-027.concurrency` now invokes two `SqlResultExportService.exportRows` calls concurrently through the existing mocked file-picker boundary in `test/runtime_audit_w12_expiry_export_test.dart:24-190`. The test checks that both independent files exist and that each full CSV is byte-for-byte equal to the fixture-matched output from the prior UI export. The exporter implementation is `lib/core/services/sql_result_export_service.dart:20-52`.

The W2 manifest locator is updated and remains `PARTIAL` / `NOT_RUN`; no acceptance is claimed. This checks concurrent artifact production through the export service and mocked picker, not OS-level concurrent file-picker behavior.
