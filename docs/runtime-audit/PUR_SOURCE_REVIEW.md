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
