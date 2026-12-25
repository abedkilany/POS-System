# M02-W2 continuation 31

**Prior head:** `81d4a7c49ec38e4f1bcb95e90fadc3ceadc87490`

**Agent configuration:** spawned with `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** evidence remains `NOT_RUN`; no application source changed. Only source inspection, structural CSV parsing, and `git diff --check` were used.

## INV-003.normal candidate for independent review

The existing W2 case `test/runtime_audit_t01c_m02_w2_costing_method_sqlite_test.dart:11-45` calls the indexed costing-method owner with a fixture reason, independently queries `costing_method_history` for the exact method/reason/active row, then correlates that persisted row ID to the exported full-store history payload. The owner transition is `setInventoryCostingMethod` at `lib/data/app_store_pricing_costing_policy.dart:486-580`; the durable transaction writes history and the active method setting before reloading history from SQLite.

The function description explicitly says no direct Settings/UI caller was found, so this witness is scoped to the public inventory-domain contract. It is a normal-success candidate with direct durable and serialized observations. The M02 lane locator is updated, but `INV-003.normal` remains `PARTIAL` / `NOT_RUN` until independent review; this test was not run and no acceptance is claimed.
