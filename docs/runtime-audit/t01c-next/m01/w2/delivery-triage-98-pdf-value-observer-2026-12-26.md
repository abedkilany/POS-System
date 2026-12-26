# M01-W2 PDF value-observer triage — 2026-12-26

**Current status: MISSING for all four keys. Proposed category: ENVIRONMENT. Execution: NOT_RUN. No acceptance is claimed.**

## Evidence at the pinned source

Source snapshot `02b8cef554d2caf26b485b6813e366963d97ee49` contains the indexed owner routes and builds generated PDFs. Existing W2 test output is only a dispatch record, PDF signature/length, or database state; no test extracts rendered monetary text and compares it with an independent expected value.

| Key | Owner/source route | Existing output evidence | Remaining requirement |
|---|---|---|---|
| `CUS-007.calculation` | `lib/features/accounts/account_statement_actions.dart:26-51`; `lib/core/services/account_statement_pdf_service.dart:55-85` | `test/runtime_audit_t01c_m01_w2_account_statement_print_test.dart:45-129` filters a 125 in-period row and a 900 out-of-period row through the selected account/date route, then checks one `%PDF-` document. It never reads the rendered amount or verifies exclusion in the PDF. | Assert the emitted statement line, sign, date inclusion and total from independent fixture values. |
| `SAL-013.calculation` | `lib/core/services/invoice_pdf_service_impl_01.dart:100-122`; `lib/core/services/invoice_pdf_service_impl_03.dart:4-36` | `test/runtime_audit_t01c_m01_w2_sales_print_dispatch_test.dart:45-95` drives invoice/credit-note PDF dispatch and checks the document signature, not rendered invoice line/total/currency text. | Assert fixture-derived invoice quantity, line value, tax/discount/total and display currency from the captured invoice PDF. |
| `PUR-014.calculation` | `lib/features/purchases/purchases_page_methods_02.dart:553-568`; `lib/core/services/purchase_pdf_service.dart:94-116` | `test/runtime_audit_t01c_m01_w2_purchase_print_route_test.dart:54-137` reaches PurchasesPage, checks one dispatched PDF and separately checks persisted item values; it does not extract the PDF's rendered amounts. | Assert fixture-derived rendered purchase quantities, line amounts and totals from the captured PDF. |
| `CSH-011.calculation` | `lib/features/cash/cash_page_methods_04.dart:94-115`; `lib/core/services/cash_shift_report_pdf_service.dart:60-135` | `test/runtime_audit_t01c_m01_w2_cash_shift_report_print_test.dart:46-100` uses expected cash 135, counted cash 135, difference 0, cash-in 50 and cash-out 15, then checks only dispatch, PDF signature and size. | Assert the rendered opening, in, out, expected, counted and difference values independently; verify detailed movement output if the detailed route is in scope. |

## Concrete missing prerequisite and safe approach

`pubspec.yaml:22-23` declares `pdf` and `printing`, which generate and dispatch output. Repository search found no PDF reader or text extraction dependency. The existing `PrintingPlatform.layoutPdf` test observers can capture bytes, but they expose no semantic text/value reader. `/usr/bin/pdftotext` exists in this Linux Cloud image, but it is not pinned by the project and is not guaranteed on the Windows test target.

A portable isolated witness can keep the current owner route and `PrintingPlatform` capture, then use an approved, pinned test-only parser compatible with the project's Windows and Linux test targets to extract rendered text and compare it against independently derived values. The missing prerequisite is owner approval of a cross-platform parser dependency (or a separate deterministic semantic output seam). Do not add a dependency or change production code in this T01c batch. These keys remain MISSING / NOT_RUN pending that prerequisite and independent review.
