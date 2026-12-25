# M02-W2 continuation 76

**Prior head:** `dc97e417eae16ddc2c249f0831860a48d5861aef`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source review only. No test, analyzer, build, application, or runtime execution. `BAR-002.retry_idempotency` remains MISSING / NOT_RUN.

## BAR-002.retry_idempotency source blocker

`BarcodeLabelsPage._print` (`lib/features/barcode/barcode_labels_page.dart:186-219`) loads print options, persists those options and logo state (`:275-307`), then calls `BarcodeLabelPdfService.printLabels`. The service (`lib/core/services/barcode_label_pdf_service.dart:119-141`) invokes `Printing.layoutPdf` with the fixed name `barcode-labels`; no per-job identity or deduplication token is supplied, and the returned platform result is not used by the owner.

Thus repeated user intents can submit another external print request. The source has no app-level replay guard, while the platform boundary exposes no verified print-job cardinality/ACK contract in the inspected path. No synthetic assertion was added; the row remains open pending a real platform printing seam and defined retry semantics.
