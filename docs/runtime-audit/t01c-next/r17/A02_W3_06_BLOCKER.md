# R17-A02-W3-06 — INV-009.retry_idempotency blocker

**Disposition:** `BLOCKED` on a stable adjustment-intent contract; execution remains `NOT_RUN`.

## Source trace and existing evidence

- `lib/data/app_store_inventory_count_reversal_batches.dart:363-389` accepts product, warehouse, batch, delta, reason and category, but no request ID. It creates `operationId` from the current microsecond timestamp, so repeating the same input creates a new movement ID and idempotency key.
- The writer uses that new ID for its stock movement and the accounting reference inside the adjustment transaction (`lib/data/app_store_inventory_count_reversal_batches.dart:395-505`). After commit it publishes the cache refresh and records the movement sync change (`lib/data/app_store_inventory_count_reversal_batches.dart:530-541`). Thus identical payloads on separate calls are not replay identity.
- `lib/features/inventory/inventory_page_split_01.dart:128-173` computes a delta from a dialog and calls the writer without a retained operation ID. The dialog and caller expose no retry token or durable receipt.
- The prior W11 expiry race witness exercises concurrent requests and checks one successful stock decrease where the second is rejected by available quantity. It does not replay the same identified intent. The R17 assignment explicitly says repeated same-input calls create distinct movements and sync events because the key is timestamp-derived.

## Required handover to unblock

The owner must specify how one confirmed disposal/count adjustment gets a stable request identity retained by the caller across retry, how its durable receipt and final result are recovered, and how a distinct user-confirmed adjustment gets a new identity even for equal values. No such contract exists on this port or UI route, so a test that invokes the same payload twice cannot certify retry idempotency. No source or witness change was made for this key.
