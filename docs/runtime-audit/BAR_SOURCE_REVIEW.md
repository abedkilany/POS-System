# BAR source review notes (T01a)

Baseline: `02b8cef554d2caf26b485b6813e366963d97ee49`. This is a per-operation applicability and residual-cell review, not runtime verification.

## BAR-001 — shared barcode scanner

`BarcodeScannerPage` is launched from product lookup, product form/unit editor, purchase entry and sales contexts. The scanner widget's callback is supplied by each caller; the indexed “Scan barcode” row therefore has caller-dependent effects. The historical source check expressly retained G/I/W/T/D/R as unknown for this shared widget because one exact same-ID operation boundary could not be bounded across all callers. No axis or mask is closed by treating the widget as a common read-only scanner. Sources: `lib/features/barcode/barcode_scanner_page.dart:11-115`; callers in `products_page_methods_01.dart:79-81`, `products_page_methods_03.dart:57-59`, `products_page_components_04.dart:40-42`, `purchases_page_methods_01.dart:107-109`.

## BAR-002 — label selection and printing

The page builds label items from selected product/unit and per-item quantity/price, loads prior print options and logo, saves options sequentially to SharedPreferences and application-support logo storage, then calls the label PDF/printing path. These boundaries make calculation, cross-module, retry, concurrency, failure-atomicity and restart applicability REQUIRED. Business sync is N/A at this print-settings/output operation. The retained R unknown has evidence that the old preference/logo state is not journaled for exact restore; it remains OPEN. Sources: `lib/features/barcode/barcode_labels_page.dart:138-220,275-306`; PDF renderer `lib/core/services/barcode_label_pdf_service.dart:65-141`.

## BAR-003 — generate missing product barcodes

The generator computes a weighted checksum digit, checks existing product barcodes, then iterates active products with empty barcode and awaits `addOrUpdateProduct` separately for each. Retry, concurrency, partial-failure and product sync applicability are REQUIRED; the generated code is part of the synchronized product. Calculation is REQUIRED. The R cell remains OPEN because no prior-value inverse or batch restore was found in the bounded source trace. Sources: `lib/features/barcode/barcode_labels_page.dart:120-159`; product persistence `lib/data/app_store_catalog_parties_expenses.dart:74-171`.

## BAR-004 — generate editor/unit/purchase barcode

The function is grouped across product, extra-unit and purchase quick-form callbacks. The generator computes a weighted check digit and writes to a text controller or draft; this action itself does not persist the business row. Calculation, caller/UI boundary, retry and concurrent draft applicability are REQUIRED. Failure atomicity, restart and sync are N/A for this draft-only operation; the later save is separately indexed. G/R remain OPEN because the grouped callbacks have different gates and no exact previous draft value is restored. Sources: `lib/features/products/products_page_methods_03.dart:85-105`, `lib/features/products/products_page_components_04.dart:15-32`, and `lib/features/purchases/purchases_page_dialog_actions_01.dart:195-217`.

## BAR-005 — copy barcode to clipboard

The callback trims the barcode, skips an empty string, and writes one value through the OS clipboard API. Cross-module, retry and concurrency applicability are REQUIRED because clipboard state is an external shared side effect. Calculation, failure atomicity, restart and business sync are N/A. R remains OPEN because the previous clipboard value is not read or saved for restoration. Source: `lib/features/products/products_page_methods_03.dart:75-82`.

## Open cells

All 11 BAR unknown cells were individually reviewed against Issue #15 comment 7847801642 and marked `REVIEWED_OPEN` with cell-specific findings in `obligations.json`. BAR-001 shared caller semantics and BAR-004 grouped routes require a scope decision; BAR-002/003/005 reversal evidence is bounded and does not prove there is no inverse.

## Residual applicability evidence sweep

BAR-001 scanner decode/output calculation and caller-to-catalog/sales boundary are REQUIRED; its bounded scanner page returns a code and does not persist business state, so retry/concurrency/failure/restart/sync are N/A. BAR-003 missing-barcode generation has a product permission, confirmation and skip boundary. BAR-005 copies the current code only to the OS clipboard, so cross-module/retry/concurrency are N/A. No camera or clipboard was used.

## Evidence-field reconciliation

Added direct evidence and per-axis rationale for BAR-001/002/004/005 input boundaries and BAR-003 product permission gate. Caller-specific scanner scope remains bounded as described above.
