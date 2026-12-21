# PUR source review notes (T01a)

Baseline `02b8cef554d2caf26b485b6813e366963d97ee49`. These are applicability dispositions only; no runtime result is inferred.

- **PUR-001 create purchase:** `app_store_purchases_create.dart#L4-L140` validates supplier/product input, normalizes payment/amounts, resolves warehouse, and conditionally posts receipt/inventory/payment/accounting state. Cross-module and persistent retry/concurrency/failure/sync axes are REQUIRED.
- **PUR-002 edit draft/posted purchase:** `app_store_purchases_draft_edit.dart#L4-L120` validates product lines, identity, status/version and allocated-payment/supplier guards; computes totals and separates draft vs received-document persistence. Invalid-boundary, calculation, cross-module, retry/concurrency/failure and sync are REQUIRED.
- **PUR-003 delete draft:** `app_store_purchases_receipt.dart#L369-L430` performs soft-delete state mutation, records a purchase delete sync event and saves purchase/sync state. Invalid-boundary and persistent-write axes are REQUIRED; amount calculation and inventory/accounting cross-domain effects are N/A for this draft-only operation.
- **PUR-004 create and receive purchase:** create/receive paths conditionally post inventory/accounting; explicit purchase return/cancel operations make reversal applicability REQUIRED.
- **PUR-005 receive existing purchase:** `app_store_purchases_receipt.dart#L4-L125` resolves the record, no-ops already received/cancelled documents, validates initial payment and coordinates receipt/inventory/cost/batch state. Invalid-boundary, calculation, cross-module, reversal and sync are REQUIRED.
- **PUR-007 create purchase return:** `app_store_purchases_return_create.dart#L4-L120` requires a received source, nonempty valid source-linked lines and quantity limits. Return inventory/accounting/sync boundaries apply.
- **PUR-008 edit purchase return:** `app_store_purchases_return_edit.dart#L4-L125` validates values, products, source ID/version/status and uses a posted-document transaction spanning return, stock/batches, supplier and accounting. The relevant axes are REQUIRED.
- **PUR-009 settle specific purchase:** `app_store_warehouse_cash_settlement.dart#L273-L380` checks amount, purchase status/type and remaining balance, allocates a supplier payment and may use a cash drawer. Payment/reversal, calculation, accounting and sync boundaries apply.

PUR-014.W and PUR-018.R were individually re-reviewed and remain OPEN. Print request source cannot prove OS spool completion. Purchase reversal paths exist, but the accepted evidence threshold for exact same-ID reversal across return variants remains unresolved.

## PUR-006/010–020 follow-up

- **PUR-006 cancel purchase / PUR-010 return purchase:** `app_store_purchases_reversal.dart#L4-L150` and `#L370-L510` validate received state and active stock movements, then coordinate inventory/batch/cost-layer and accounting journal reversals transactionally. Reversal, quantity, persistence, failure, concurrency and sync axes apply.
- **PUR-011 cash refund / PUR-012 collect cash refund for purchase return:** `app_store_warehouse_cash_transfers_refunds.dart#L562-L700` derives the allowable supplier refund and validates purchase-return/cash context. `payment_voucher_service_methods_04.dart` and `payment_voucher_service_methods_03.dart#L485-L580` create cash-ledger, drawer and journal entries transactionally with idempotency/pending-sync state. These operations affect financial state.
- **PUR-013 history:** `purchases_page_methods_01.dart#L540-L625` is a read/display route; business calculation and mutation axes are N/A within this operation boundary. Query missing/empty/fallback cases are REQUIRED.
- **PUR-014 print:** `purchases_page_methods_02.dart#L553-L575` calls PurchasePdfService and displays an error on failure. PDF money rendering and OS print boundaries apply. Business persistence/reversal/restart/sync are N/A; repeated/overlapping external print requests are applicable. PUR-014.W remains OPEN because physical print completion is external.
- **PUR-015/016/017 purchase draft line add/edit/remove:** dialog and line handlers (`purchases_page_dialog_actions_01.dart#L347-L410`, `purchases_page_dialog_ui.dart#L650-L710`) mutate unsaved draft form data, with line/product/amount boundaries. Durable retry/concurrency/failure axes are N/A for the bounded UI line operations.
- **PUR-018 clear workstation cart:** `purchase_workstation_page.dart#L227-L245` requires confirmation for a nonempty in-memory cart; amount derivation, cross-domain, persistent and sync axes are N/A.
- **PUR-019 duplicate purchase template:** `purchases_page.dart#L440-L465` passes existing purchase data into an editable form; the duplicate is not persisted until a separate save operation.
- **PUR-020 edit received purchase:** `app_store_purchases_draft_edit.dart#L4-L120` validates version, payment and supplier constraints and drives posted-document persistence with stock/accounting dependencies and sync updates.

PUR-001/002 draft reversal applicability and PUR-015/016/017 line-level inverse operations are REQUIRED where source-backed follow-on create/edit/remove operations exist. PUR-003 delete and PUR-018 clear reversal remain pending under OD-009 because neither source path shows a same-ID restore/preimage route. PUR-019 duplicate-template reversal/restart are N/A because the template remains transient until a separate save.

## Evidence-field reconciliation

Added direct source evidence for PUR-011 refund input, persistence, supplier/cash/accounting link, idempotency, concurrency, failure and reversal applicability; PUR-014 print permission review; PUR-015/016 transient draft line validation/calculation; and PUR-018 cart-clear confirmation boundary. PUR-014's print callback has no local permission check in the cited method; REQUIRED records the access-control behavior to review, not a passing gate.
