# M02-W2 continuation 118

**Prior head:** `209576ac8af0f211d4805f720aba26485c0de55f`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** behavioral witness strengthened and source-reviewed; structural checks only. No test, analyzer, build, application, or runtime execution. `INV-003.normal` remains PARTIAL / NOT_RUN.

## INV-003 successful costing-method transition

The W2 costing-method case calls `setInventoryCostingMethod(FIFO)` and now asserts the active in-memory method changed, before directly reading exactly one open FIFO `costing_method_history` row and checking its method/reason/effective_to postimage plus the same transition in the full-store snapshot (`test/runtime_audit_t01c_m02_w2_costing_method_sqlite_test.dart:11-44`). Source transition and history persistence are in `lib/data/app_store_pricing_costing_policy.dart:486-580` and `lib/data/app_store_persistence_sync_core.dart:370-380`.

This is a successful normal path for the SQLite test store. Production remains locked to Batch and the test does not establish production non-Batch behavior or the UI route. Keep PARTIAL / NOT_RUN pending independent review.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully; candidate recorded without acceptance.
