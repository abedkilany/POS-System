# A06 W2 local progress notes

Worker branch: `audit/t01c/next/r12-a06-w2` (based on R12 plan commit `b5c50cf11066e93183f8785e5acc64b9dfb48516`). This note is an A06 worker record; it does not change central ledgers or projections.

## R12-F2-01 — BAR-002 physical reads/writes and restart

**Blocked at the assigned route/ownership boundary.** The R12 task points to `lib/features/barcode/barcode_scanner_page.dart`, which is the camera scanning widget and does not perform label printing or print-option persistence. The actual label flow is in `lib/features/barcode/barcode_labels_page.dart`, owned by A02-W2 in `R12_FILE_OWNERS.csv`; this worker did not edit that file.

The immutable witness at revision `620119fe8537f593e0114be9d721182b243aec1d`, file `test/runtime_audit_w10_barcode_test.dart`, hashes to `3b9c65bed6e3040f7d622bc48a46ab67871670dba575d8d8668e7dd772ae120f`. Selector: `barcode print settings load saved dates and price option after store reload`. It checks production/expiry dates and `showPrice` loaded into the print-options dialog after initializing a fresh `AppStore`. This is scoped evidence for preference reads after store reinitialization; it does not independently inspect a generated print artifact or the persisted logo file. No code or central record changed for this blocked task.

## R12-F2-05 — INV-025 retry/idempotency

Prior witness at revision `dc015c3112b3f4bc8c9a7420fe483de9cec566f9`, file `test/runtime_audit_w12_printing_test.dart`, hashes to `a55f14351d18d40eafd38f73b4362fb42c97a7c1d13ef74bf73682705110f70a`. Selector: `AUD-T01C-W12-024 warehouse inventory report builds without changing stock`. It builds the PDF twice and asserts PDF headers and unchanged stock-movement count; it does not call the platform print dispatch.

Candidate source change: `lib/features/inventory/inventory_page_split_03.dart` (SHA-256 `f0178c2473509111f741ce36a4309668cef0dce6169dd3b671c60fd4c7fe6d1c`) keeps a per-warehouse in-flight guard, disables that warehouse's print button while dispatch is active, and restores it when the current dispatch completes or errors. A later click after completion remains available as a separate reprint intent. Focused regression candidate: `test/runtime_audit_R12_A06_W2_inventory_print_idempotency_test.dart` (SHA-256 `d9b41f7647f8cd18f2806d1f51aeab5eef7185b6483700505f67b596ab457de0`), selector `AUD-T01C-R12-A06-W2-INV025-I-01 overlap dispatches once and later reprint is allowed`; it holds the platform result pending and checks one dispatch, disabled UI during that pending dispatch, no second dispatch, then re-enabled UI after completion and a second dispatch for a deliberate later click.

No tests, analyzer, build, app, or Actions were run. The candidate source and witness are static only; no runtime pass is claimed.

## R12-F2-04 — DLV-004 retry/idempotency

Cross-owner review only; no A02-W3 file was edited. `lib/features/sales/delivery_notes_page.dart` already guards `_printNote` per note ID while its `SimpleReportPdfService.printReport` future is active, and the print button is disabled for that note during the in-flight request. It removes the guard in `finally`, so a later deliberate print is available. R4 M01 row 42 identifies the same in-flight guard and says no platform observer was present. Narrow A02-W3 request: add a platform observer regression that holds a same-note first `layoutPdf` call, verifies a second tap does not dispatch, then resolves it and verifies a later deliberate print dispatches once more; assert exact PDF header/name and unchanged delivery-note/business state. No prior witness is listed for this requirement; no source defect was observed in the owned route.

## R12-F2-09 — SAL-019 calculation

The assigned sales share route passes the selected `Sale` to `InvoicePdfService.shareInvoice`; the renderer reads item line totals and sale subtotal, discount, tax, and total in unowned `invoice_pdf_service_impl_01.dart` / `impl_02.dart`. Existing pinned witness `test/runtime_audit_w01_sales_behavior_test.dart` at revision `9f65f04fa7fedc9dc74be5c22ad8310a8d0fd8b9` hashes to `a488ba7c2453bec31ddf6c3bb3d353f4ac73401fdb93ecf89c1fa4491c10c22d`. Selector `AUD-T01C-W01-0033 invoice sharing sends the built PDF and changes no sale data` observes filename, PDF header, and nonmutation, not rendered arithmetic.

Candidate black-box witness: `test/runtime_audit_R12_A06_W2_sale_invoice_calculation_test.dart`, selector `AUD-T01C-R12-A06-W2-SAL019-C-01 shared PDF shows fixture line and total amounts` (SHA-256 `3c9fa1d93a903ca5c2e3129b25d0831c2c5fde8038afb0860f4cfcacd1d44a63` at commit `da0ca47`). It uses two known fixture lines (`2 × $10.00`, `3 × $4.50`) and a `$3.25` discount, observes the exact PDF bytes at the `sharePdf` MethodChannel, inflates PDF streams, extracts literal text, and compares `$ 20.00`, `$ 13.50`, `$ 33.50`, `$ 3.25`, and `$ 30.25` in the exported artifact. This black-box text extraction is scoped to the English fixture and current Helvetica output path; it does not cover arbitrary fonts or locales. The witness is static only; no test execution is claimed.

## R12-F2-10 — SAL-019 retry/idempotency

Both owned invoice-workflow share buttons now call `_shareSaleInvoice`. Its in-flight request map is keyed by store ID and sale ID; overlapping same-sale shares return the existing future, and completion removes the key so a later deliberate click remains a new share intent. It does not promise OS-level deduplication or acceptance receipts.

The UI regression is in the registered `test/runtime_audit_R12_A06_W2_sale_invoice_calculation_test.dart`, selector `AUD-T01C-R12-A06-W2-SAL019-I-01 same invoice share stays one in flight and later click shares again`. It reaches the SalesPage invoice-history share button, holds the `sharePdf` MethodChannel result pending, verifies a second tap yields no second dispatch, releases the first call, and verifies a later deliberate tap dispatches one more named PDF. Existing W01-0033 evidence retains the unchanged business-table snapshot check. This is a static candidate; the test was not run.
