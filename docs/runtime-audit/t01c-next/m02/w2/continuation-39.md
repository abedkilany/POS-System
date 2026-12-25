# M02-W2 continuation 39

**Prior head:** `4ba66da1b7d0be72ff67c933c94a8c6bc2237f47`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** candidate remains `NOT_RUN`; no application source changed. Structural checks only; no test, analyzer, build, or app execution.

## INV-005.cross_module candidate

Strengthened `test/runtime_audit_inventory_adjustment_edit_test.dart:103-156`. The test already exercised the public posted-adjustment edit and directly observed its inventory movement effect, but did not inspect the accounting receiver. It now queries the original journal, the posted reversal linked by `reversed_entry_id`, the v2 replacement journal, and both journals’ persisted debit/credit lines. Given five seeded units at unit cost four, then an edit to two units, the accounting observations require a balanced 20 reversal and balanced 8 replacement.

The owner reverses the original accounting entry inside the edit transaction (`lib/data/app_store_inventory_adjustment_edit.dart:221-230`) and posts the replacement with reference `$operationId:inventory_adjustment_edit:v2` (`:396-417`). The journal query guard requires the replacement active record (`:465-486`); the accounting writer computes adjustment lines from quantity, category and value (`lib/core/services/accounting_service_inventory_mutations.dart:256-320`). The new test directly verifies the ledger effects instead of relying on the owner’s internal guard. The row stays `PARTIAL` / `NOT_RUN` pending independent review; no other accounting consumer is inferred.
