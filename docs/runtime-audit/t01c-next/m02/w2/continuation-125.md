# M02-W2 continuation 125

**Prior head:** `26a14addc4627dab8b084c64f455f162d48a8ca1`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** behavioral witness strengthened and source-reviewed; structural checks only. No test, analyzer, build, application, or runtime execution. `INV-003.retry_idempotency` remains PARTIAL / NOT_RUN.

## INV-003 same-method replay row cardinality

The existing stock-settings case selects Batch, captures in-memory history cardinality, repeats the same Batch selection, then checks active method and in-memory history remain unchanged. It now also directly counts `costing_method_history` before/after the replay and asserts durable cardinality is stable (`test/runtime_audit_stock_settings_test.dart:63-82`). The setter returns before transition writes when the requested method is already active and costing history is nonempty (`lib/data/app_store_pricing_costing_policy.dart:486-503`).

This supports same-method replay idempotency for the SQLite test-store path. Keep PARTIAL pending independent review and broader side-effect scope; candidate remains NOT_RUN.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully; candidate recorded without acceptance.
