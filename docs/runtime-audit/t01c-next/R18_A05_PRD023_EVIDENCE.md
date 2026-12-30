# R18-A05 — PRD-023.retry_idempotency

**Disposition:** PARTIAL / OPEN_POLICY_OR_CONTRACT / NOT_RUN  
**Selector:** `AUD-T01C-R18-A05-PRD023-RETRY-01` (bounded source review)  
**Baseline:** `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`

## Caller and current behavior

- The indexed caller is the Products page price-list action in
  `lib/features/products/products_page_methods_02.dart:78-215`. Empty product
  sets and cancellation in field selection return before dispatch. Apply
  captures a selection; cancelling the preview also exits before dispatch.
  Pressing Print awaits `PriceListPdfService.printPriceList`.
- `lib/core/services/price_list_pdf_service.dart:77-105` builds the PDF from
  the captured product list and fields, then calls `PrintService.printPdf`.
  The call carries no print-intent ID or persistent attempt record.
- `PrintService.resolveSelection` uses configured defaults when the print
  options dialog is dismissed (`print_service.dart:71-102`); that dismissal
  does not cancel output. PDF construction occurs before native dispatch
  (`print_service.dart:140-159`), so a construction error is pre-dispatch.
- `PrintService.printPdf` awaits the internal dispatch outcome but returns
  `Future<void>`; its optional `onPrintResult` callback is not supplied by the
  price-list caller (`print_service.dart:39-69`). An `unknown` result throws
  `PrintDispatchUnknown`. The internal direct-print path checks each plugin
  boolean. A rejected first copy returns `rejected`; rejection or exception
  after an accepted copy becomes unknown (`print_service.dart:161-195`). A
  system layout result is a boolean, while a thrown platform error through
  this legacy wrapper is rethrown without a durable receipt
  (`print_service.dart:199-212`).

## Remaining contract gap

The code has no stable identity connecting a retry to an earlier invocation,
no durable acceptance receipt, and no printer or spool query to resolve an
ambiguous result. A later deliberate Print press therefore cannot be
distinguished from a retry of the same user intent. Multi-copy output can be
partially accepted before the result becomes unknown. Source review cannot
prove same-intent replay cardinality or guarantee that deduplication will not
suppress a deliberate reprint.

The print owner must define a receipt and lookup/deduplication contract for a
stable print-intent identity, including cancellation, acceptance, unknown
results, and partial multi-copy dispatch. No application-side deduplication
or exactly-once claim is supported until that contract exists. This key
remains `PARTIAL / OPEN_POLICY_OR_CONTRACT`; no code or test behavior was
changed for it and execution remains `NOT_RUN`.

## Source fingerprints

- `lib/features/products/products_page_methods_02.dart` —
  `13b361e3a2af5b4acc561c8278796e17553b764126b083aba01de7a9123a1129`
- `lib/core/services/price_list_pdf_service.dart` —
  `d568cffea621048bf78420258038ff2918b76fdd6650e211808e12dbe6797c0c`
- `lib/core/services/print_service.dart` —
  `b84be3b190fc937fcb2722eaf9a782520e884005c34604214a353de3b18158bd`
