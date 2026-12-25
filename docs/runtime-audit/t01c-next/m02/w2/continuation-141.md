# M02-W2 continuation 141

**Prior head:** `ffe9dad95418b5ccf9b0d3b0179e01b247e0c52e` (the architect CSV confirms this distinct row remains open).

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source-grounded print replay-contract review; structural checks only. No test, analyzer, build, application, or runtime execution. `INV-025.retry_idempotency` remains PARTIAL / NOT_RUN.

## INV-025 warehouse inventory print replay

The warehouse row Print button calls `_printWarehouseInventory`, which builds the row list and delegates to `WarehouseInventoryPdfService.printWarehouseInventory` (`lib/features/inventory/inventory_page_split_03.dart:125-143`; `lib/core/services/warehouse_inventory_pdf_service.dart:74-104`). The service reaches static platform `Printing.directPrintPdf` or `Printing.layoutPdf` (`lib/core/services/print_service.dart:70-115`) without a replay token, dedupe result, artifact ID, or completion receipt. A repeat could be an intentional reprint or duplicate retry, but this boundary cannot distinguish/count the platform job. Builder-only evidence does not exercise the UI print action. Keep PARTIAL / NOT_RUN pending a deterministic output adapter contract.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
