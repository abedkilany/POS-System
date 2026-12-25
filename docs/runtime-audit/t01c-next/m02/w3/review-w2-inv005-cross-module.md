# Independent review: W2 INV-005.cross_module

Reviewed remote worker commit `1acdcb46a74997abe592187157fa59afe737eb3f` without executing tests.

The candidate is scoped to the posted inventory-adjustment edit. Its owner path reverses the original `inventory_adjustment` journal inside the edit transaction, posts the v2 replacement through `recordManualInventoryAdjustmentInTransaction`, and checks that a posted replacement journal exists. The test independently queries the original entry, its posted reversal via `reversed_entry_id`, the v2 replacement entry, and both journals' durable lines. For the fixture's five units at cost 4 changed to two units, it checks 20/20 reversal totals and 8/8 replacement totals.

This supports the specific cross-module claim that the inventory edit reaches and changes the accounting journal with the expected reversal and replacement values. The test does not assert the individual account IDs or each line's debit/credit orientation, and it has not run. Preserve `PARTIAL` / `NOT_RUN`; do not treat this review as runtime acceptance.

Source references:

- `lib/data/app_store_inventory_adjustment_edit.dart:221-230` (reverse original journal)
- `lib/data/app_store_inventory_adjustment_edit.dart:396-417` (post v2 replacement)
- `lib/core/services/accounting_service_inventory_mutations.dart:256-320` (journal line construction and posted entry)
- W2 candidate test at reviewed commit: `test/runtime_audit_inventory_adjustment_edit_test.dart:103-156`

Review basis: static source and assertion inspection only; no test, analyzer, build, or application execution.
