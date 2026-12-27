# R11 central review — batch 14

Four scoped acceptances, all NOT_RUN. All 226 architect assignments have a delivered row-level report (72 M01 / 43 M02 / 111 M03). They are not all independently accepted or independently re-reviewed yet. No wholesale import of unreviewed tests or application code; four selected witnesses and one scoped source repair were integrated at 56b131e0b86061d65c3a648302f3053f41cb0b98. Remaining open: 365 of 3428.

## Immutable inputs
- central: 3cb078ed8b81149309879aac6e4d0d94fe3a7ffd
- m01: d7f82d282095a7ad78d7bcdf83b80ca978c3f995
- m02: 5b56b1350e8f958f1c1e04b7682068db3f785366
- m03: e05a739969b6aa30c142c1136f1ec9e58a875b57

## Accepted in this batch
- SET-018.failure_atomicity: Windows/SQLite scoped scanner configuration: the actual saveSettings call stages all three scalar values in one SQLite transaction; a late injected settings insert failure preserves both durable mirrors and live readback, rehydrates the scalar mirror, and a successful retry proves the expected three-value postimage. Non-SQLite fallback and UI presentation outside scope. NOT_RUN. — test/runtime_audit_r11_scanner_atomicity_test.dart#12; SHA-256 a1ac400073f29ea9ef2ffa76219b2e04e65269706663d046cc918b4dc67471ba
- SAL-019.cross_module: Source trace verifies the Sales share callback invokes InvoicePdfService.shareInvoice, which builds PDF and calls Printing.sharePdf. Imported focused service witness posts a real credit sale, captures two named PDF payloads at the mock OS share boundary and checks independent pre/post business-table snapshots unchanged. Actual OS delivery and UI permissions outside scope. NOT_RUN. — test/runtime_audit_r11_invoice_share_test.dart#113; SHA-256 3f60c69f8156428d1e5452046b41e09938d76c36ed449466b644472d1bfe5826
- SAL-019.restart: The scoped service witness shuts down the original AppStore and SQLite connection, initializes the validated file and a fresh AppStore, selects the same persisted sale ID and observes the named PDF at the mocked share platform channel. Not a claim of OS delivery or GUI restart. NOT_RUN. — test/runtime_audit_r11_invoice_share_test.dart#153; SHA-256 3f60c69f8156428d1e5452046b41e09938d76c36ed449466b644472d1bfe5826
- AUX-002.failure_atomicity: Windows-gated download service witness exercises the real HTTP staged short-body rejection after attempt-directory creation, confirms failed attempt cleanup, prior bytes/path and exact independent settings/local_key_values record preserved. Removed mismatched-version getDownloadedInstallerPath probe because it clears the saved record. Installer launch, shell UI and errors during alternate failure stages are outside this scoped witness. NOT_RUN. — test/runtime_audit_t01c_m03_w2_update_failure_preserves_previous_test.dart#12; SHA-256 7f9c86f5b76d2fc390347402407df4bccc3c45cf36eae2a15b930ca8c3757e2a

## Specific findings not accepted
- PUR-012.retry_idempotency: at R10 app_store_warehouse_cash_transfers_refunds.dart, refundPurchaseReturnCash checks refundable entitlement before looking up the stable replay identity, and payment_voucher_service_methods_03.dart has the same ordering. The cited W02 test expects 6 on replay after full exhaustion; this source appears to return 0 instead. Resolve replay contract and ordering before accepting, with a stable-key postimage. Do not treat this as runtime-observed failure.
- PUR-012.concurrency: the voucher service determines refundable amount before its transaction; two distinct keys can potentially observe the same entitlement. Existing race witness does not assert the exact outcomes of both calls. Review the write-lock and recheck entitlement inside the transaction, use two detailed durable results. NOT_RUN.
- M03 updater witness: mismatched-version getDownloadedInstallerPath lookup itself deletes the previous record; corrected the imported test to read durable preimage directly. Do not use mismatch lookup as an independent read.
- Central AUX-004: current candidate reads the legacy products_v4 local_key_values mirror; typed product persistence can bypass that mirror (BusinessSqliteStore.saveKeyJson typed route). Review actual typed rows and sync state for all impacted categories before acceptance; do not copy whole central branch yet.
- M02 SEC-014 tests verify local SQLite state only and do not prove the LoginGate peer-response/transport path; keep open.
- Other M01/M02/M03 and central repair rows remain pending independent semantic review. R10 delivery reports contain exact per-row evidence; reuse instead of restarting inventory. No test execution, CI, Analyzer, Build or app launch; no PR or main merge.

## Next
Prioritize already-authored exact tests, then central source defects and approved contract gaps. R11 routing contains only current open IDs; R10 is historical. Do not claim complete review of all delivered rows.
