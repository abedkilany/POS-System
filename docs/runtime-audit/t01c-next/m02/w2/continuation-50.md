# M02-W2 continuation 50

**Prior head:** `00341e082d3f8697625b852c4a6e60dee825d20b`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** candidate remains `NOT_RUN`; structural CSV/JSON validation and `git diff --check` only. No test, analyzer, build, or app execution.

## INV-025.physical_reads_writes W2 candidate

Strengthened `test/runtime_audit_w12_printing_test.dart:102-132`. The populated report input is now derived from a direct `warehouse_inventory` query keyed by store, warehouse and product, with exact expected stock of three. Those rows are passed to `WarehouseInventoryPdfService.buildWarehouseInventoryPdf`; returned bytes are checked for the `%PDF-` header and stock movement cardinality is unchanged. The service builds the PDF from nonzero rows (`lib/core/services/warehouse_inventory_pdf_service.dart:20-32,74-104`).

This observes durable input and the generated in-memory PDF artifact. It does not observe `PrintService.printPdf` reaching Printing.layoutPdf/directPrint or an OS/printer artifact (`warehouse_inventory_pdf_service.dart:107-133`), so keep the row PARTIAL / NOT_RUN pending independent review and platform-level output evidence.
