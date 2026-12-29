- **Owner:** A01 W3, coordinated by the A01 architect. Keep the change on the A01 branch; do not modify the central ledger.
- **Scope:** Synchronize fixed-asset creation state for authorized devices in the same company. The `fixed_assets` row and its already-mapped acquisition journal and accounting audit rows are in scope. Depreciation schedule serialization remains a separate operation and is not claimed here.
- **Files and exact changes:**
  - `lib/core/services/local_database_service.dart`: add `fixedAssets: fixed_assets` to both the top-level Phase 8 table registry and the public `LocalDatabaseService.phase8AccountingSnapshotTables` registry.
  - `lib/core/services/local_database_service_impl_02.dart`: include `fixed_assets` in full snapshot replacement deletion order and Phase 8 delta upsert order. Use the existing `updated_at` delta selector and generic primary-key upsert.
  - `lib/core/snapshot/unified_snapshot.dart`: include `fixedAssets` in the `cash_accounting` unified snapshot section.
  - `test/runtime_audit_r17_a01_w3_acc017_sync_test.dart`: exercise create-asset full snapshot serialization, later delta capture, same-company receiver readback, foreign-store rejection, and successful delta application. Execution remains `NOT_RUN`.
- **Existing mappings reused:** `journalEntries` and `accountingAuditLog` remain the authoritative synchronized representations of the acquisition posting and its create audit event; no second journal or audit mapping is introduced.
- **Coordination:** W2-02 separately adds `cheques` to the same Phase 8 registry/catalog/order files. Integrate both non-overlapping collection additions together; preserve both mappings and their tests.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. Source/test evidence is authored and remains `NOT_RUN` pending central review.

The R17 shared-file ownership manifest does not assign these paths to another
architect. W2 proposes these narrowly scoped edits so the existing Phase 8
accounting transport carries the exact cheque row changed by `settleCheque`:

| Path | Planned change | Ownership / boundary |
| --- | --- | --- |
| `lib/core/services/local_database_service.dart` | Add the `cheques` collection to both Phase 8 snapshot table maps. | A01 implementation; no exclusive cross-architect owner listed. |
| `lib/core/snapshot/unified_snapshot.dart` | Include `cheques` in the existing cash/accounting snapshot section. | A01 implementation; no exclusive cross-architect owner listed. |
| `lib/core/services/local_database_service_impl_02.dart` | Add `cheques` to full-snapshot delete/insert order and receiver insert order; retain generic updated-at delta capture and upsert behavior. | A01 implementation; no exclusive cross-architect owner listed. |
| `test/runtime_audit_r17_a01_w2_acc012_sync_test.dart` | Add a source-to-same-company-receiver settlement-status delta witness and a foreign-company rejection assertion. | W2 witness; no test execution. |

No transport, company identity, permission, or dataset behavior outside cheque
row delivery is in scope. The receiving route's existing store-id check remains
the company-isolation guard. Test evidence will remain `NOT_RUN`.

## R17-A01-W2-05 — ACC-014.reversal (Close accounting period)

No source implementation patch is proposed for this key. The indexed close
route sets a period to `closed`, stores `closed_at` and `closed_by`, and appends
a `close_period` audit row. The service exposes no reopen or same-period
compensation method, and the accounting-period UI offers close only. Existing
behavior also uses the closed status to block journal reversal. Reopening would
remove that guard, so it cannot be inferred as a safe implementation detail.

The only planned artifact is
`test/runtime_audit_r17_a01_w2_acc014_reversal_test.dart`, which records the
closed status, closure metadata and original audit row, then checks that a
repeated close does not duplicate or erase them. This is a bounded source/state
witness, not reversal coverage. The exact owner decision remains whether a
closed period may be reopened while preserving closure history, or must be
corrected only through forward postings in a later/open period. Test evidence
will remain `NOT_RUN`.

## R17-A01-W2-06 — CSH-011.calculation (Print shift report)

The R17 shared-file ownership manifest does not assign these paths to another
architect. W2 proposes extracting the exact cash-in/cash-out aggregation used
by the cash-shift PDF table into a small typed value object. The focused test
will derive expected totals directly from its fixture and call the production
PDF builder, which loads the embedded font theme.

| Path | Planned change | Ownership / boundary |
| --- | --- | --- |
| `lib/core/services/cash_shift_report_pdf_service.dart` | Route the summary-table totals through a deterministic `CashShiftReportTotals` value computed from movements. | A01 implementation; no exclusive cross-architect owner listed. |
| `test/runtime_audit_r17_a01_w2_csh011_calculation_test.dart` | Assert exact fixture-derived amounts and build the production summary/detail PDFs. | W2 witness; no test execution. |

The work is limited to report calculation and rendering inputs; print dispatch
and external delivery remain outside the value oracle. Test evidence will
remain `NOT_RUN`.

## R17-A01-W2-09 — CUS-008.calculation (Print unpaid customer accounts)

The assignment's `lib/data/app_store_domains_security.dart` ownership note
routes that shared file to A03-W2; W2 will not edit it. The indexed report UI
reads each customer balance through the accounting domain and owns the
positive-receivable filtering. W2 proposes extracting the report's positive
balance filter, descending sort, and displayed total into a deterministic
report model that the PDF renderer consumes.

| Path | Planned change | Ownership / boundary |
| --- | --- | --- |
| `lib/features/customers/customers_page.dart` | Build the report model from the already-read non-walk-in customer balances. | A01 task route; no exclusive cross-architect owner listed. |
| `lib/core/services/customer_receivables_pdf_service.dart` | Render rows and summary total from the same report model. | A01 implementation; no exclusive cross-architect owner listed. |
| `test/runtime_audit_r17_a01_w2_cus008_calculation_test.dart` | Assert fixture-derived positive balances/order/total and build the production PDF. | W2 witness; no test execution. |

The work does not change ledger balance ownership or print delivery. Test
evidence will remain `NOT_RUN`.

## R17-A01-W2-10 — CUS-008.retry_idempotency (Print unpaid customer accounts)

The shared ownership manifest assigns `lib/data/app_store_domains_security.dart`
to A03-W2; W2 will not edit it. W2 proposes carrying the existing dispatch
outcome contract into this report's print service and UI caller. The UI will
preserve its in-flight guard, ask before retrying an unknown dispatch, and ask
before a later explicit reprint after acceptance. Accepted-state memory is
limited to this CustomersPage widget lifetime; a fresh process starts a new
user-initiated print intent.

| Path | Planned change | Ownership / boundary |
| --- | --- | --- |
| `lib/core/services/customer_receivables_pdf_service.dart` | Return `PrintDispatchOutcome` using `PrintService.printPdfWithOutcome`, retaining the same report and PDF construction. | A01 service path; no exclusive cross-architect owner listed. |
| `lib/features/customers/customers_page.dart` | Add outcome-aware unknown/reprint confirmations and accepted state while keeping overlapping-tap suppression. | A01 indexed UI route; no exclusive cross-architect owner listed. |
| `test/runtime_audit_r17_a01_w2_cus008_retry_idempotency_test.dart` | Drive CustomersPage with a fake PrintingPlatform for overlapping dispatch, unknown retry confirmation, and accepted reprint confirmation; assert dispatch call counts. | W2 witness; no test execution. |

No customer/account data, permissions, security-domain behavior, or printer
transport is changed. Test evidence will remain `NOT_RUN`.

## R17-A01-W2-11 — EXP-001.retry_idempotency (Create expense draft)

W2 proposes a request-scoped receipt for the indexed draft-create path. The
request identity and payload fingerprint will be persisted in the same
authoritative SQLite transaction as the draft, audit and sync outbox. A replay
of a committed create intent will return as a no-op even after the expense was
subsequently edited; reusing the request ID for different content or a
different preexisting entity will fail. The expense form's retry action will
reuse the submitted entity ID as its request ID; a fresh form submission
generates a new ID. No shared outbox helper changes are proposed.

| Path | Planned change | Ownership / boundary |
| --- | --- | --- |
| `lib/data/app_store_catalog_parties_expenses_expense_posting.dart` | Add optional stable request identity for authoritative draft creation, store receipt atomically with draft/audit/outbox, and no-op matching committed replays before considering current draft state. | A01 expense writer path; no shared helper change. |
| `lib/features/expenses/expenses_page_split_01.dart` | Retry a failed new draft save with the same request identity; keep ordinary edits separate. | A01 indexed create UI route. |
| `test/runtime_audit_r17_a01_w2_exp001_retry_idempotency_test.dart` | Inject a late outbox failure then retry the same intent; verify replay after an intervening edit, request payload mismatch rejection, distinct new intent, and durable row/audit/sync counts. | W2 witness; no test execution. |

The request receipt is only for explicit new-draft creation, not edit calls.
Non-authoritative storage cannot claim durable replay support. Test evidence
will remain `NOT_RUN`.

## R17-A01-W2-07 — CSH-012.calculation (Print cash transaction receipt)

The R17 shared-file ownership manifest does not assign these paths to another
architect. W2 proposes a small typed receipt field projection for the existing
persisted transaction amount, currency, reference and direction. The focused
test will assert exact fixture values and build the production receipt PDF
through the embedded Arabic-font loader.

| Path | Planned change | Ownership / boundary |
| --- | --- | --- |
| `lib/core/services/cash_receipt_pdf_service.dart` | Route amount/currency, reference and direction rendering through `CashReceiptPdfFields.fromTransaction`. | A01 implementation; no exclusive cross-architect owner listed. |
| `test/runtime_audit_r17_a01_w2_csh012_calculation_test.dart` | Assert exact persisted receipt fields and build the production PDF artifact. | W2 witness; no test execution. |

The work does not derive or post a new amount and does not assert external
printer delivery or decoded PDF text. Test evidence will remain `NOT_RUN`.

## R17-A01-W3-06 — ACC-018.reversal

- **Owner:** A01 W3, coordinated by the A01 architect. Avoid `lib/features/accounting/accounting_page_advanced_journal.dart`, which is owned by A01 W1.
- **Scope:** Reverse all currently active depreciation schedule entries for one selected asset as one linked compensation operation. Require an active asset, posted unreversed source journals, and a reversal date outside closed/locked periods. Keep original schedule rows soft-deleted and original journal rows reversed with linked inverse entries. The operation is one-time against the current active schedule set; a later depreciation run creates new schedule rows as a new operation.
- **Files and exact changes:**
  - `lib/core/services/accounting_service_fixed_assets.dart`: add an atomic service method that validates the entire active schedule set before writing, invokes the existing journal reversal helper for each depreciation ID, soft-deletes each active schedule row, and writes an attributable reversal audit row per schedule.
  - `lib/core/services/accounting_service.dart`: expose the service method.
  - `lib/features/accounting/accounting_page_advanced.dart`: expose a reverse-depreciation action for active fixed assets without changing the W1-owned advanced journal page.
  - `lib/features/accounting/accounting_page_advanced_assets.dart`: add a confirmation/reason dialog and report service refusal to the user.
  - `test/runtime_audit_r17_a01_w3_acc018_reversal_test.dart`: assert linked inverse journal values, preserved original rows/audits, exact retry cardinality, and closed-period refusal. Execution remains `NOT_RUN`.
- **Existing helper reused:** `reverseEntryForReference(referenceType: 'fixed_asset_depreciation', referenceId: depreciationRowId)` creates the linked inverse journal. This patch must keep all per-entry reversals, schedule updates, and reversal audit writes in one outer SQLite transaction.
- **Boundary:** No depreciation schedule synchronization or bulk all-assets depreciation behavior is included.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. Source/test evidence remains `NOT_RUN` pending central review.

Witness proposal: `test/runtime_audit_r17_a01_w1_acc016_retry_test.dart`,
selector `replaying the selected default tax profile preserves state without a second sync event`.
It calls the same domain method used by the indexed UI route twice with the
same three profiles/default selection, then compares the profile JSON and
durable `store_profile` sync event count. Execution remains NOT_RUN by plan.

## R17-A01-W1-14 — SUP-002 retry idempotency

Primary owner: A02-W2 (`lib/data/app_store_catalog_parties_expenses.dart`,
implemented in the current split at
`lib/data/app_store_catalog_parties_expenses_catalog_parties.dart:73-145`).
A01 does not edit this owner-exclusive file.

`_SupplierDialog` returns an edited supplier to
`suppliers_page.dart:545-570`. Replaying the same resulting supplier through
`addOrUpdateSupplier` currently always applies `_withSyncMeta`, appends an
`update` sync event, saves, and queues a supplier audit record. Add a semantic
no-op guard before sync metadata and `_recordSyncChange`: compare the existing
supplier's persisted business fields with the incoming normalized fields, and
return without revision, sync, save, or audit side effects when they match.
Keep a different field edit as a distinct update.

Witness proposal: `test/runtime_audit_r17_a01_w1_sup002_retry_test.dart`,
selector `replaying the same supplier edit preserves one update and its sync/audit history`.
It snapshots the supplier row (including `updated_at` and version), sync event
count, and flushed audit count before and after an identical replay, then has a
separate distinct-edit witness. Execution remains NOT_RUN by plan.

## R17-A01-W3-07 — ACC-018.sync

- **Owner:** A01 W3, coordinated by the A01 architect. Preserve the previously recorded W2-02 cheque mapping and W3-05 fixed-asset mapping in the same Phase 8 files.
- **Scope:** Synchronize the fixed-asset depreciation schedule rows created by one-asset depreciation, their already-mapped journal entries/audits, and later soft-deletion state when those rows are reversed. Do not claim schedule coverage through the fixed-assets row alone.
- **Files and exact changes:**
  - `lib/core/services/local_database_service.dart`: add `fixedAssetDepreciation: fixed_asset_depreciation` to both Phase 8 table registries.
  - `lib/core/services/local_database_service_impl_02.dart`: delete schedule rows before journal/assets on full snapshot replacement; upsert schedule rows after `journal_entries`; capture deltas where `created_at >= cursor OR deleted_at >= cursor`, because this table has no `updated_at` column.
  - `lib/core/snapshot/unified_snapshot.dart`: include `fixedAssetDepreciation` in the cash/accounting section after fixed assets/journals.
  - `test/runtime_audit_r17_a01_w3_acc018_sync_test.dart`: assert one-asset schedule+journal in a full snapshot, a later schedule+journal delta, same-company receiver state, foreign-store rejection, and valid delta readback. Execution remains `NOT_RUN`.
- **Existing mappings reused:** `fixedAssets`, `journalEntries`, and `accountingAuditLog` remain the existing source/transport for the asset, depreciation posting, and associated audit entries. No separate depreciation journal mapping is introduced.
- **Boundary:** This witness covers one-asset depreciation rows. It does not claim broader all-assets depreciation behavior or replace source write authorization.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. Source/test evidence remains `NOT_RUN` pending central review.

## R17-A01-W3-08 — ACC-019.sync

- **Owner:** A01 W3, coordinated by the A01 architect. No source changes are planned for the W1-owned advanced journal page.
- **Scope:** Prove that the existing all-assets depreciation operation's schedule rows synchronize across authorized same-company devices for more than one active asset. Include each linked depreciation journal and posting audit, then verify foreign-store rejection and receiver state. This is an all-assets sync witness; source serialization is already supplied by the W3-07 Phase 8 mapping.
- **Files and exact changes:**
  - `test/runtime_audit_r17_a01_w3_acc019_sync_test.dart`: create two depreciable assets, call `runDepreciationForAllAssets` through a deterministic period, verify both schedules and linked journals/audits in the full snapshot, create a later all-assets period delta, and verify same-company receiver application plus foreign-store rejection. Execution remains `NOT_RUN`.
- **Existing mappings reused:** W3-07's `fixedAssetDepreciation` registry/catalog, full snapshot delete/upsert ordering, and `created_at OR deleted_at` delta selection cover all schedule rows irrespective of whether the service is called for one asset or all assets. Existing `fixedAssets`, `journalEntries`, and `accountingAuditLog` mappings remain reused.
- **Boundary:** Do not change accounting execution policy, source write authorization, or all-assets depreciation behavior. No application UI or W1-owned file changes.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. The witness remains `NOT_RUN` pending central review.

## R17-A01-W3-09 — CUS-007.calculation

- **Owner:** A01 W3. Do not change account ledger widget dispatch or PDF/print transport for this numeric calculation key.
- **Scope:** Provide a fixture-derived numeric oracle for a customer account statement's date-bounded movements, opening balance, running balances, debit/credit totals, and closing balance. Verify the customer statement PDF still renders through the bundled/validated font path.
- **Files and exact changes:**
  - `lib/core/services/account_statement_pdf_service.dart`: expose a small immutable calculation result used by the PDF builder, carrying ordered statement lines and opening/debit/credit/closing totals. Preserve the existing filter (exclude deleted/out-of-range rows), stable date/id order, signed running balance, and profile-specific amount formatting. Correct `_money` so negative opening/running/closing balances retain their minus sign; the prior `.abs()` discarded the customer balance direction in the PDF.
  - `test/runtime_audit_r17_a01_w3_cus007_calculation_test.dart`: use fixed customer transaction fixtures for prior, in-range, boundary, future, and deleted rows; assert exact numeric line/sign/total values and build a PDF with an embedded theme font, asserting valid PDF output. Execution remains `NOT_RUN`.
- **Boundary:** No changes to transaction persistence, customer ledger balance policy, print dispatch, unrelated report calculations, or shared UI. The negative-sign formatting correction is limited to account statement balance values; debit and credit columns remain nonnegative amounts.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. The witness remains `NOT_RUN` pending central review.

## R17-A01-W3-10 — CUS-007.retry_idempotency

- **Owner:** A01 W3. Keep this key on account-statement print dispatch; do not change ledger transactions or print accounting state.
- **Seam:** `lib/features/accounts/account_statement_actions.dart` keeps its existing in-flight picker key `(normalized storeId, normalized accountType, accountId)` and passes a stable caller-owned `requestId` through `AccountStatementPdfService.printAccountStatement` and `PrintService.printPdfWithOutcome` to the `PrintingPlatform` external output.
- **Supported replay outcome:** Add a per-intent dispatch registry with `inFlight`, `accepted`, and `unknown` states. A same-ID in-flight call joins/suppresses; a completed accepted ID is suppressed on replay; a definite pre-dispatch failure or explicit transport `false` clears the ID and permits retry with that same ID through an explicit Retry action. A transport exception after dispatch starts becomes `unknown` and same-ID replay is suppressed to avoid a possible duplicate. A multi-copy direct print with at least one accepted copy and a later false/exception is `unknown`, not rejected. Surface the ambiguous result and require explicit user confirmation to start a new intent with a fresh ID. A deliberate new print gets a fresh ID and can produce one new output. Do not claim exactly-once physical delivery after an unknown printer result, and do not persist statement-print records.
- **Files and exact changes:**
  - `lib/features/accounts/account_statement_actions.dart`: provide the request identity for each user-selected print intent while retaining the current account-scoped picker concurrency guard; show an actionable same-ID Retry after definite failure and an ambiguity confirmation before a fresh-ID print after unknown outcome.
  - `lib/core/services/account_statement_pdf_service.dart`: carry the request identity into the intent registry and use same-ID outcomes to suppress accepted/unknown replay; retain up to 256 completed accepted/unknown intents in process memory, with active intents never evicted.
  - `lib/core/services/print_service.dart`: expose `printPdfWithOutcome` for accepted/rejected/unknown status, distinguishing pre-dispatch PDF-generation failure from transport errors; keep `printPdf` as the legacy API that throws a typed exception for unknown output so other callers retain their exception behavior.
  - `test/runtime_audit_r17_a01_w3_cus007_retry_test.dart`: with a controlled `PrintingPlatform`, assert overlapping suppression, accepted replay suppression, a definite rejection followed by same-ID Retry, raw pre-dispatch PDF-build failure with zero transport calls, unknown-outcome same-ID suppression and surfaced ambiguity, and a user-confirmed fresh-ID print. Execution remains `NOT_RUN`.
- **Boundary:** No changes to transaction persistence, customer ledger state, printer behavior, or unrelated print operations. Accepted/unknown tracking is in-memory for the current process and bounded to the 256 most recent completed intents; older intents and process restarts have no replay-suppression guarantee. Other `PrintService.printPdf` callers can ignore accepted/rejected return values; transport exceptions continue propagating as typed exceptions.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. The witness remains `NOT_RUN` pending central review.
## R17-A01-W2-12 — EXP-017.failure_atomicity (Edit expense type)

This correction retains W1's `_catalogMutations` serialization coordinator and
its indexed catalog operations. The existing `_saveCatalog` atomic two-key
SQLite transaction remains the commit boundary. W2 adds an actual type-manager
fault/retry witness and makes failed legacy merge/type/category writes reload
the durable preimage and expose a retry action.

| Path | Planned change | Ownership / boundary |
| --- | --- | --- |
| `lib/features/expenses/expenses_page_split_03.dart` | Preserve `_catalogMutations`; on persistence errors restore the durable category/type preimage and show a Retry action, including the legacy merge path. | A01 shared indexed catalog route; W1 serialized behavior preserved. |
| `test/runtime_audit_r17_a01_w2_exp017_failure_atomicity_test.dart` | Drive the actual type manager; trigger failure on the second settings insert, check both preimages and visible state, invoke the UI Retry action, then check successful persisted/visible state and unchanged sync counters. | W2 witness; no test execution. |

Scope is the authoritative SQLite settings transaction. No LocalDatabaseService
implementation or non-SQLite fallback behavior is changed or claimed. Test
evidence remains `NOT_RUN`.

## R17-A01-W2-13 — RPT-017.invalid_boundary (View operational summary)

The indexed Reports page calls `ReportsSnapshotService.summaryFor` for its
operational summary. There is no user-selected date range or selection field;
the page supplies local current time and the snapshot derives day/month
half-open windows. W2 proposes a focused SQL-backed snapshot witness using the
first day of the month following a seeded sale as the boundary reference.

| Path | Planned change | Ownership / boundary |
| --- | --- | --- |
| `test/runtime_audit_r17_a01_w2_rpt017_invalid_boundary_test.dart` | Call the ReportsPage snapshot service with the next-month reference; assert prior-month sale is excluded from current day/month and cash totals while the sale row and daily metric remain unchanged. | W2 witness; no test execution. |

No source change is proposed because the half-open date behavior is already
defined in the indexed snapshot query. This witnesses that boundary, not a
user-facing date picker. Test evidence remains `NOT_RUN`.

## R17-A01-W3-11 — EXP-010.calculation (Print expense statement)

- **Owner:** A01 W3. Avoid W2-owned `lib/features/expenses/expenses_page_split_01.dart`; keep the calculation and witness in the PDF service boundary.
- **Scope:** Expose a fixture-readable immutable expense statement calculation consumed by PDF generation; verify date/status filters, same-date ID ordering, debit/credit direction for cancellation, raw totals and two-decimal currency display, plus embedded-font PDF output.
- **Files and exact changes:**
  - `lib/core/services/account_statement_pdf_service.dart`: add `calculateExpenseStatement` over the existing PDF row rules; sort equal-date rows by ID for deterministic output; keep raw amount values and derive debit, credit, and net totals without early rounding; make the PDF builder consume those calculation lines.
  - `test/runtime_audit_r17_a01_w3_exp010_calculation_test.dart`: fixed USD fixtures with prior, in-range, exact inclusive end-of-day, just-after-end, draft, deleted, posted and cancelled expenses. Assert exact raw line/totals, displayed two-decimal values, PDF header and `/FontFile2`. Selector: `EXP-010 expense statement applies date, status, sign and rounding rules`. Execution remains `NOT_RUN`.
- **Fixture oracle:** Date range 2037-02-01 through 2037-02-28 23:59:59.999999 UTC. Include cancelled `a-cancelled` 3.256 and posted `z-posted` 15.126 on Feb 1; posted boundary `m-boundary` 4.004 at `to`; just-after, draft, deleted, and prior rows are excluded. Equal-date rows sort by ID. Expected raw debit 19.13, credit 3.256, net 15.874; display `$19.13`, `$3.26`, `$15.87` with default USD precision two.
- **Delivery status:** `SOURCE_READY` in `13fe56b4cdd224c673521de593fbbd68be32f3f2`; the selector above remains `NOT_RUN`.
- **Boundary:** No expense persistence or W2-owned UI changes. No business amount rounding before display formatting.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. The witness remains `NOT_RUN` pending central review.
## R17-A01-W2-14 — SUP-006.calculation (Print supplier account statement)

W2 adds a supplier-focused numeric and renderer witness against the public
`AccountStatementPdfService` calculation and supplier PDF builder. The shared
statement service remains unchanged in this key.

| Path | Planned change | Ownership / boundary |
| --- | --- | --- |
| `test/runtime_audit_r17_a01_w2_sup006_calculation_test.dart` | Assert fixture-derived supplier opening/running/closing balances, signed debit/credit totals, inclusive end-date row, deleted/future exclusion, currency rounding, and semantic values extracted from the production themed PDF. | W2 witness; no test execution. |

No printer dispatch or external delivery claim is made. Test evidence remains
`NOT_RUN`.

## R17-A01-W3-12 — EXP-010.retry_idempotency

- **Owner:** A01 W3. Leave W2-owned `lib/features/expenses/expenses_page_split_01.dart` unchanged; retain the store-scoped in-flight guard in `lib/features/accounts/account_statement_actions.dart`.
- **Seam:** `printExpenseStatementForPeriod` creates an intent ID after date/account selection, dispatches through `AccountStatementPdfService.printExpenseStatement` and shared `_dispatchPrintIntent`, then calls `PrintService.printPdfWithOutcome`. Its same-ID accepted/unknown state is shared with customer statement dispatch.
- **Supported replay outcome:** Same-ID overlaps join/suppress; accepted and unknown same-ID replays suppress while retained among the 256 newest completed process-local intents. Explicit rejection or pre-dispatch failure removes the ID and allows same-ID Retry. Unknown outcome stays recorded and is shown with confirmation; only confirmation creates a fresh-ID print. Retry callbacks reacquire the original store-scoped in-flight guard; fresh-ID confirmation keeps the already active guard while dispatching.
- **Files and exact changes:**
  - `lib/core/services/account_statement_pdf_service.dart`: route expense statement dispatch through the shared typed outcome registry.
  - `lib/features/accounts/account_statement_actions.dart`: pass expense request IDs, implement same-ID Retry and unknown confirmation/fresh-ID flow, and reacquire `_printingExpenseStatementStoreIds` for Retry.
  - `lib/core/services/print_service.dart`: call `printPdfWithOutcome` from statement paths while `printPdf` preserves legacy behavior for other callers.
  - `test/runtime_audit_r17_a01_w3_exp010_retry_test.dart`: controlled print outcomes cover overlap/store guard, accepted replay, definite rejection/retry, unknown replay suppression and confirmed fresh ID, plus pre-dispatch failure with zero output calls. Selector: `EXP-010 same intent suppresses accepted replay and retries rejection`. Execution remains `NOT_RUN`.
- **Boundary:** No expense page UI, expense persistence, or printer transport changes. Same-ID accepted/unknown suppression is in-memory and limited to the 256 newest completed intents; older IDs and process restarts have no replay guarantee.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. The witness remains `NOT_RUN` pending central review.

## R17-A01-W3-13 — EXP-011.calculation

- **Owner:** A01 W3. Do not edit W2-owned `lib/features/expenses/expenses_page_split_01.dart`.
- **Scope:** Make single-expense PDF amounts fixture-readable and verify original currency precision and USD-reference precision in the rendered output.
- **Files and exact changes:**
  - `lib/core/services/expense_pdf_service.dart`: add an immutable amount calculation consumed by PDF generation. Pass the store profile to `formatCurrency` for the original amount so the configured currency decimal precision applies.
  - `test/runtime_audit_r17_a01_w3_exp011_calculation_test.dart`: use a posted expense with original 1,000,000 LBP and USD reference amount 11.1734; assert raw currency/amount and exact formatted strings; build the PDF and inspect its content/font markers. Selector: `EXP-011 individual expense PDF formats original and reference amounts`. Execution remains `NOT_RUN`.
- **Fixture oracle:** With the default profile currency definitions, original amount is `LBP 1,000,000` (zero decimals) and reference value is `$11.17` (two decimals). PDF summary rows consume these exact calculated strings.
- **Boundary:** No expense persistence or W2-owned page changes; do not round stored amounts, only format for display.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. The witness remains `NOT_RUN` pending central review.

## R17-A01-W3-14 — EXP-011.retry_idempotency

- **Owner:** A01 W3. Do not edit W2-owned `lib/features/expenses/expenses_page_split_01.dart`; keep retry/confirmation behavior behind `ExpensePdfService`.
- **Scope:** Preserve the existing normalized `(storeId, expenseId)` in-flight guard and add stable same-intent replay handling for individual expense PDFs.
- **Supported replay outcome:** `printExpenseWithIntent` uses accepted/rejected/unknown outcomes. Same-ID overlaps are suppressed by the existing guard; accepted and unknown IDs suppress replay within the 256 most recent completed process-local intents. Definite rejection clears state and enables same-ID Retry. Unknown results remain recorded and require confirmation before a fresh-ID print. Each ordinary user tap without an explicit ID starts a fresh intent. No physical or durable exactly-once guarantee is claimed.
- **Files and exact changes:**
  - `lib/core/services/expense_pdf_service.dart`: add stable per-intent dispatch registry, route through `PrintService.printPdfWithOutcome`, provide same-ID Retry and unknown confirmation/fresh-ID behavior in the service wrapper, and keep existing store+expense guard.
  - `test/runtime_audit_r17_a01_w3_exp011_retry_test.dart`: controlled output checks overlap suppression, accepted replay, rejection/retry, unknown replay suppression, confirmation/fresh ID, and pre-dispatch failure without output. Selector: `EXP-011 same expense intent suppresses replay and controls retry`. Execution remains `NOT_RUN`.
- **Boundary:** No page/UI edits, expense record changes, or print transport changes. Accepted/unknown suppression is in-memory and limited to the 256 most recent completed intents; older IDs and process restarts have no replay guarantee.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. The witness remains `NOT_RUN` pending central review.

## R17-A01-W3-04 — ACC-017.reversal

- **Owner:** A01 W3. Do not edit W1-owned `lib/features/accounting/accounting_page_advanced_journal.dart`.
- **Scope:** Provide safe attributable compensation for fixed-asset acquisition before depreciation begins. The operation is allowed only for an active asset with no depreciation schedule rows and an original posted acquisition journal; if cash-funded, its original cash operation and ledger movement must still be posted. The reversal must satisfy open accounting-period rules.
- **Files and exact changes:**
  - `lib/core/services/accounting_service_fixed_assets.dart`: add an atomic acquisition reversal that preserves the original asset, journal, cash operation, cash ledger row and audits; append a linked inverse journal and (when cash-funded) linked inverse cash ledger row, mark the cash operation reversed and asset inactive, and make same-ID replay a no-op.
  - `lib/core/services/accounting_service.dart`: expose the reversal service method.
  - `lib/features/accounting/accounting_page_advanced.dart` and `lib/features/accounting/accounting_page_advanced_assets.dart`: expose a fixed-asset action and confirmation/reason flow without using the W1-owned advanced journal page.
  - `test/runtime_audit_r17_a01_w3_acc017_reversal_test.dart`: cover noncash linked inverse/history preservation, cash ledger/drawer compensation and idempotency, and refusal after depreciation or in a closed period. Selectors: `ACC-017 noncash acquisition reversal preserves linked journal history`; `ACC-017 cash acquisition reversal compensates ledger and drawer once`; `ACC-017 reversal blocks depreciation and closed accounting periods`. Execution remains `NOT_RUN`.
- **Boundary:** Reversal applies before the first depreciation row and only when the original operation is still posted and its reversal date passes the open-period check. It compensates by adding linked inverse records; it does not delete or rewrite original accounting/cash history. No acquisition reversal after depreciation.
- **Verification restriction:** No test, analyzer, build, application, or Actions execution. The witness remains `NOT_RUN` pending central review.
