# M02-W2 continuation 140

**Prior head:** `e9eb35f09a1ba7fdc2d77d8457586878bc14a7a0` (the architect CSV confirms this distinct row remains open).

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source-grounded PDF calculation evidence review; structural checks only. No test, analyzer, build, application, or runtime execution. `INV-025.calculation` remains PARTIAL / NOT_RUN.

## INV-025 warehouse report numeric cell

`buildWarehouseInventoryPdf` filters rows and writes the product name, code, `_formatQuantity(row.stock)`, and unit into a PDF table, then returns bytes (`lib/core/services/warehouse_inventory_pdf_service.dart:20-87`). The current candidate obtains a direct warehouse quantity and passes it to the builder but only checks the `%PDF-` signature (`test/runtime_audit_w12_printing_test.dart:104-132`). There is no semantic artifact-content assertion, so the expected rendered quantity is unproven. Keep PARTIAL / NOT_RUN pending a PDF-content oracle; this does not claim a formatting defect.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
