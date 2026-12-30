# R18-A05 — SAL-014.concurrency

**Disposition:** PARTIAL / OPEN_IMPLEMENTATION_OR_CONTRACT / NOT_RUN  
**Selector:** `AUD-T01C-R18-A05-SAL014-CONCURRENCY-01` (bounded source review)  
**Baseline:** `4efb5d6db6d6b91571378a6703e3dc9b7edb3f9e`

## D04 requirement and caller

D04 requires versioned, serialized quick-grid saves and rejection of stale
conflicts so separate editors cannot silently replace newer layout state.
`SalesPage` loads the shared `sale_quick_product_pages_v1` setting into its
own `_quickPages` collection (`sales_page_quick_products.dart:204-218`).
Entering edit mode copies only that widget's local collection as an undo
snapshot (`:138-144`). Save clears the edit snapshot and queues the widget's
complete layout JSON (`:146-153,340-343`). There is no base revision or
compare-and-swap check against the current persisted layout.

`SerializedQuickProductPagesWriter` chains calls in invocation order
(`serialized_quick_product_pages_writer.dart:1-18`). It limits simultaneous
writes, but each invocation unconditionally persists the caller's snapshot.
Two independent SalesPage/editor instances that began from one base layout
can therefore save different whole snapshots in order; the later stale
snapshot may overwrite the earlier editor's changes without a conflict.

## Existing witness scope

`test/runtime_audit_a07_sal014_quick_grid_concurrency_test.dart` has a writer
unit witness for one-at-a-time invocation order (`:40-78`). Its widget witness
then saves successive layouts through one mounted SalesPage (`:80-152`). The
second edit begins after the first editor submitted its save; the same widget
already holds the updated local layout when that second edit starts. These
observations support serialized same-page saves, but do not exercise two
independent stale editor snapshots or assert that a stale save is rejected.
They do not satisfy D04 stale-conflict protection.

## Remaining gap

No app-wide or SQLite-backed layout revision is stored and checked when an
editor saves. A valid follow-up must give each editing session a base version
and reject a stale write at the shared persistence boundary; a test must
overlap two independent editor instances, then verify the stale result is
rejected and the latest complete durable layout remains intact. The existing
serialization witness must not be represented as stale-write protection.

No code or test behavior was changed for this key. Keep it
`PARTIAL / OPEN_IMPLEMENTATION_OR_CONTRACT`; execution remains `NOT_RUN`.

## Source fingerprints

- `lib/features/sales/sales_page_quick_products.dart` —
  `ff2efd1379fc8dc2f84fc2a77e93f371d3503b00b71a1c17f5e89b350519d5a6`
- `lib/features/sales/serialized_quick_product_pages_writer.dart` —
  `bb634673d25f343f54a98130134ffa8f8808b9a2308419a9120037734a426fb2`
- `test/runtime_audit_a07_sal014_quick_grid_concurrency_test.dart` —
  `da15c05cb547fc10ba397cd2fe28df9409758307a72ce2dc0763755053a7fcfe`
