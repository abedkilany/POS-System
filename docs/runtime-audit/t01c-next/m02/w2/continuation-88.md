# M02-W2 continuation 88

**Prior head:** `d5259a5ac8084e2c9b359c03169bee73716b1aa5`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review and structural checks only. No test, analyzer, build, application, or runtime execution. `SET-015.failure_atomicity` remains MISSING / NOT_RUN.

## SET-015.failure_atomicity policy split

Strengthened `AUD-T01C-M02-W2-SET-015-FA-01` at `test/runtime_audit_t01c_m02_w2_negative_cash_replay_failure_test.dart:61-107`. The candidate captures and matches the initial in-memory and AccountingService cash policy, injects failure on `store_profile_v5`, then asserts both the AppStore profile and `AccountingService.allowNegativeCashBalance` reflect the attempted value while the independently read durable profile remains at its preimage.

`updateStoreProfile` sets `_storeProfile`, configures AccountingService, records sync change and invokes `_saveDirty` (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-357`). `AccountingService.configureMoneyPolicy` replaces the shared cash-balance policy projection (`lib/core/services/accounting_service_inventory_setup.dart:27-35`). The candidate records a failure split across cache, the process-wide accounting policy and durable profile; this is not proof of acceptable rollback or compensation. Keep the row open pending an approved failure outcome.
