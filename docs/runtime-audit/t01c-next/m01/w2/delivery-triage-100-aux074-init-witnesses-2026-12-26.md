# M01-W2 AUX-074 initialization witness review — 2026-12-26

**Proposed category: TEST_ONLY for both keys. Current status remains PARTIAL; execution is NOT_RUN. No acceptance is claimed.**

## Exact source and shared witness

- Source snapshot: `02b8cef554d2caf26b485b6813e366963d97ee49`, `lib/core/storage/sqlite/ventio_drift_database_methods_01.dart:105-130` invokes accounting foundation initialization; `ventio_drift_database_methods_08.dart:99-115,171-189` seeds and reasserts default payment accounts, cost centers and branches.
- Test revision: `dc015c3112b3f4bc8c9a7420fe483de9cec566f9`.
- Test file: `test/runtime_audit_w03_accounting_behavior_test.dart`.
- Full-file SHA-256: `7ddf77d2cc5e5a41115ac4f2b44f765cfb6b8f271fba6a337b9b60b5fece9c5c`.
- The central witness line locators are accurate at this pinned test revision (they drifted in the current W2 branch copy); use the pinned revision and selectors below.

## AUX-074.invalid_boundary

Selector at line 1372: `foundation migration restores designated Arabic labels on legacy accounting defaults` (test lines 1371-1409). The fixture makes persisted default account/payment-account/cost-center/branch labels inconsistent with canonical legacy values (lines 1374-1387), runs `initializeFoundation`, then queries SQLite and asserts canonical Arabic names and descriptions for each table (lines 1391-1408). This is a deterministic invalid legacy-data boundary with independent expected persisted values. It is test-only evidence, not an application input error claim.

## AUX-074.reversal

Selector at line 1307: `foundation initialization recovers after an aborted default account seed` (test lines 1306-1368). A SQLite trigger aborts the default `acc_assets` seed (lines 1309-1341); the fixture asserts no partial `accounts`, `accounting_settings`, or `payment_accounts` rows remain (lines 1343-1353). After removing the trigger, it reruns initialization and asserts the canonical seeded account plus dependent settings/payment rows exist (lines 1355-1367). Under Owner Decision 05's migration/recovery rule, this is a safe-recovery witness for failed foundation initialization; it does not claim an inverse operation after a successful seed.

At reconciliation `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`, both rows are PARTIAL and `accepted_case_keys` is empty. This review proposes the more specific TEST_ONLY planning category because exact deterministic SQLite witnesses exist; it does not change the central ledger, claim execution, or count the existing cases again.
