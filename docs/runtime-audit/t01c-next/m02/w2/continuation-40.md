# M02-W2 continuation 40

**Prior head:** `1acdcb46a74997abe592187157fa59afe737eb3f`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review only for the W3 candidate; no tests, analyzer, build, or app were run.

## Independent source review: W3 AUX-064.invalid_boundary at `bb9aa89b4ef426967c623412df370776180302ae`

Reviewed the W3 patch and `test/runtime_audit_w12_accounting_migration_test.dart:62-101` against `lib/core/services/accounting_service_inventory_setup.dart:196-284` and startup handling at `lib/data/app_store_startup_migrations.dart:111-134`.

The test clears the migration marker, posts five units at unit cost two, then lowers the authoritative persisted batch unit cost to one. This creates a $5 physical valuation against the $10 posted inventory GL fixture. The migration computes GL and physical totals, rejects a difference above $0.05, writes a `blocked:<difference>` marker, returns false, and does not enter the reclassification journal-post path. The witness checks false, the durable blocked marker, and unchanged journal-entry count. That is a meaningful invalid valuation boundary and verifies the defined no-reclassification behavior. I found no axis-specific technical gap that would require preserving PARTIAL; recommend architect acceptance for AUX-064.invalid_boundary. The W3 ledger was not changed by this W2 review, and evidence remains NOT_RUN.
