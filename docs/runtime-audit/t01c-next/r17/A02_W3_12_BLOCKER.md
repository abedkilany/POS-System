# A02 W3-12 — PRD-023 retry/idempotency boundary

**Disposition:** PARTIAL / OWNER_DECISION / NOT_RUN  
**Selector:** `AUD-T01C-R17-PRD023-RETRY-01` (source review; no runtime witness)  
**Indexed operation:** print the product price list from `products_page_methods_02.dart`.

## Source trace

- `lib/features/products/products_page_methods_02.dart:78-83` exits when the product-field selection dialog is cancelled. The preview dialog's Cancel action at lines 193-195 closes without calling the print service. Its Print action closes the preview and awaits `PriceListPdfService.printPriceList` at lines 196-211.
- `lib/core/services/price_list_pdf_service.dart:77-105` builds a PDF from the captured product list/field selection and passes it to `PrintService.printPdf`; there is no request identity, persisted attempt record, spool receipt, or result value in this API.
- `lib/core/services/print_service.dart:34-58` uses the per-document defaults when the print-options dialog is dismissed. Therefore dismissing those options is not a print cancellation. The field-selection and preview cancellations above are pre-dispatch exits.
- `lib/core/services/print_service.dart:83-89` creates the PDF bytes before platform dispatch. A PDF/font/build exception there is a pre-dispatch failure. At lines 91-108 configured direct printing awaits one native call per requested copy; a failure after an earlier copy was accepted leaves an unknown printed-copy count. At lines 112-117 the system print dialog is awaited. Native/platform errors after dispatch do not establish whether output reached the printer. The awaited plugin return values are discarded in both paths, so the app does not retain a cancellation/acceptance receipt.
- A deliberate second press/re-open creates another print-service invocation with no stable same-intent identity. It is indistinguishable to the app from a retry after an ambiguous platform error. No app-owned spool/query interface was found in this route.

## Exact remaining contract

The route can distinguish its own pre-dispatch cancellation exits from entering the print service, and source construction failures occur before dispatch. Once native direct-print or layout dispatch begins, this code has no durable printer receipt or queryable job identity to distinguish confirmed cancellation, accepted output, and an unknown result. Direct-print copies can also partially complete before an error. Consequently, source-only assertions cannot prove same-intent retry cardinality or preserve a deliberate reprint as a distinct intent.

To close this axis, the print owner must specify a printer/spool receipt contract that reports cancellation versus acceptance and supports lookup or deduplication by a stable print-intent identity, including partial multi-copy dispatch. Until that external contract exists, do not add app-side deduplication that could suppress an intentional reprint, and do not claim idempotency. No source behavior or schema was changed; execution remains NOT_RUN.
