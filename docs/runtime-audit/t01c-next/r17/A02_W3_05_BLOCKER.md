# R17-A02-W3-05 — INV-008.retry_idempotency blocker

**Disposition:** `BLOCKED` on the owner-approved repeated-status intent contract; execution remains `NOT_RUN`.

## Source trace and existing evidence

- `lib/data/app_store_inventory_count_reversal_batches.dart:283-306` exposes `setExpiryBatchStatus(batchId, status)` with no request identity. It commits the batch status update, then records a status sync change.
- `lib/core/services/batch_inventory_service_methods_01.dart:205-237` validates supported status strings, but its update always sets `version = version + 1`; it does not compare the existing status or deduplicate an operation.
- `lib/features/inventory/inventory_page_split_01.dart:118-121` calls the setter with only the batch ID and selected status. No UI request identity is retained for retry.
- `test/runtime_audit_w11_stock_expiry_test.dart` selector `AUD-T01C-W11-INV008-STATUS-RACE` at line 614 calls the same `blocked` status twice and asserts version advances twice and two `status` sync events are recorded. This establishes the current behavior, but does not determine whether those calls represent a replay or two deliberate confirmations.
- The R17 assignment's central action requires same-intent replay to be distinguished from a distinct confirmed intent. Repeated payload equality alone cannot make that distinction, and no status-specific owner rule was found in the indexed source or existing witness.

## Required handover to unblock

The owner must decide whether selecting an already-current status is a no-op or a new auditable transition. If a retry may repeat one accepted request, the writer and UI need an agreed stable request identity and replay receipt semantics; a distinct deliberate confirmation must retain its chosen behavior. Until that is specified, a witness asserting either deduplication or a new event would invent policy. No source or test change was made for this key.
