# M02-W2 continuation 38

**Prior head:** `41d1d0e7d726643842b3ed09cfe03f0af7bb9d88`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** candidate remains `NOT_RUN`; no application source changed. Structural checks only; no test, analyzer, build, or app execution.

## INV-007.failure_atomicity candidate

Added `test/runtime_audit_t01c_m02_w2_waste_reversal_failure_atomicity_test.dart:11-108`. The candidate seeds seven stock units, posts a two-unit waste loss, and injects a deterministic SQLite trigger on the reversal journal insert. The owner opens its transaction at `lib/data/app_store_inventory_adjustments_waste.dart:539`, restores batch or legacy cost state and writes reversal movement rows at `:540-614`, then writes the accounting reversal at `:619-640`. The trigger targets the journal insert in `lib/core/services/accounting_service_journal_reversals.dart:465-489`.

After the expected failure, direct SQL checks require stock to remain at five, no reversal movement, the original posted waste journal still active, no reversal journal, and no `reverse_waste` sync event. The owner emits sync only after transaction completion (`app_store_inventory_adjustments_waste.dart:642-657`), so the candidate checks that post-transaction effect separately. The row remains `PARTIAL` / `NOT_RUN` pending independent review. This injected failure does not certify normal reversal behavior or remote sync delivery.
