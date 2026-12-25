# M02-W2 continuation 13

**Prior head:** `291a6e9a0c54846c33bf79b9790c0ba4ea4953e2`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only source inspection, structural CSV parsing, and `git diff --check` were used.

## `MFG-012.normal` technical blocker

The selected-orders owner gathers selected rows and then calls `ManufacturingPdfService.printManufacturingOrders` (`lib/features/inventory/manufacturing_page_methods_01.dart:352-430`). That service calls the static `PrintService.printPdf` (`lib/core/services/manufacturing_pdf_service.dart:295-320`), which dispatches to `Printing.layoutPdf` or `Printing.directPrintPdf` (`lib/core/services/print_service.dart:70-115`). There is no app-level injectable transport/result boundary to assert that the selected-orders action successfully delivered an artifact to the platform. Calling the PDF byte builder alone would only prove generation and would not certify this indexed print action.

The W2 row remains `PARTIAL` / `NOT_RUN`. Its former implicit source locator has been replaced with these exact implementation references; no speculative normal-path witness was added.
