# M02-W2 continuation 102

**Prior head:** `8929ac2d391e34be95d4473e3a9fac4979d64f50`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** existing unrun witness reviewed and row-specific evidence mapped; structural checks only. No test, analyzer, build, application, or runtime execution. `SET-015.cross_module` remains PARTIAL / NOT_RUN.

## SET-015 settings-to-accounting consumer evidence

Existing `AUD-T01C-W15-008` changes `allowNegativeCashBalance` through `updateStoreProfile`, asserts the exact durable profile value and sync payload, reloads, then verifies the receiving `AccountingService` policy value. With a drawer balance of 10, the accounting guard rejects a 25-unit outflow while the setting is false and allows the guard check after enabling the setting (`test/runtime_audit_w15_device_policy_test.dart:208-233`). The owner writes/configures the shared profile policy (`lib/data/app_store_persistence_sync_core_maintenance.dart:343-356`); `CashBalancePolicyService` applies the profile flag to outflow admission (`lib/core/services/cash_balance_policy_service.dart:18-37`, exposed through `accounting_service_inventory_setup.dart:32-48`).

This evidence concerns the settings-to-accounting policy consumer. It does not claim that a cash transaction was posted by the guard call. Keep PARTIAL pending independent review; all evidence remains NOT_RUN.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully; candidate recorded without acceptance.
