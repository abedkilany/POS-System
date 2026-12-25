# M02-W2 continuation 23

**Prior head:** `2d58c64b37142feebfe070fcfd1304a235c1cc20`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only source inspection, structural CSV parsing, and `git diff --check` were used.

## BAR-002.retry_idempotency remains MISSING

The indexed action builds a selected label list on every `_print()` call and invokes `BarcodeLabelPdfService.printLabels` after saving options (`lib/features/barcode/barcode_labels_page.dart:186-219`). The service calls `Printing.layoutPdf` with a builder that regenerates the document, with no operation key, replay token, or result/acknowledgment (`lib/core/services/barcode_label_pdf_service.dart:119-141`). Repeating the same UI intent therefore has no code-level deduplication contract.

The stored print options and logo are separate preference/file writes (`lib/features/barcode/barcode_labels_page.dart:275-307`); they do not identify or settle a particular print request. The current test tree contains no barcode-label replay case (the old W10 candidate paths are absent). A structural source reference cannot establish the cardinality of printer jobs or the outcome of an interrupted/retried platform print. No safe-retry assertion is made; the M02 row remains `MISSING` and `NOT_RUN` pending a behavioral test with a controlled print-platform seam and an exact repeated-intent oracle.
