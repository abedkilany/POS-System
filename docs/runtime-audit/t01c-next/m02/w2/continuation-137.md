# M02-W2 continuation 137

**Prior head:** `97cd777d08f735c77edc01d27285684b1f7b605d`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** strengthened an unrun multi-layer calculation witness; structural checks only. No test, analyzer, build, application, or runtime execution. `PRD-019.calculation` remains PARTIAL / NOT_RUN.

## PRD-019 weighted inventory cost discrimination

The cost snapshot fixture now creates two stock layers for the same product and warehouse: four units at cost 7, then two units at cost 13 after updating the product reference cost. Direct SQL reads verify both `(quantity, unit_cost)` pairs and derive carrying value `4×7 + 2×13 = 54`, total quantity 6, and weighted unit cost 9. The test compares those independently derived values with `productCostSnapshotForProduct`; the product reference cost is 13, so either single-source value differs from the expected 9 (`test/runtime_audit_product_catalog_test.dart:248-342`). This discriminates weighted aggregation; no last-purchase behavior is claimed here.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
