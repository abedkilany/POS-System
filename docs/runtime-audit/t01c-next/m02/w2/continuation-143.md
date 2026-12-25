# M02-W2 continuation 143

**Prior head:** `c0c3336c0195bc3b52086d5010e6d61c311a1cb5` (the architect CSV confirms this distinct row remains open).

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** strengthened an unrun direct-read postimage witness; structural checks only. No test, analyzer, build, application, or runtime execution. `INV-025.physical_reads_writes` remains PARTIAL / NOT_RUN.

## INV-025 warehouse row postimage

The test reads the exact warehouse/product quantity from SQLite, passes it into two PDF builds, then independently repeats the same SQL aggregation after building and asserts the quantity is unchanged. It also checks the total stock-movement row count is unchanged (`test/runtime_audit_w12_printing_test.dart:102-169`). This strengthens the read/write evidence for PDF construction only; platform print dispatch remains outside the observer.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
