# M02-W2 continuation 90

**Prior head:** `a4302cec82691fc5a3a34a68d37389709084a982`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source/test review and structural checks only. No test, analyzer, build, application, or runtime execution. `SET-015.physical_reads_writes` remains PARTIAL / NOT_RUN.

## SET-015.physical_reads_writes direct durable row

Extended `AUD-T01C-W15-008` at `test/runtime_audit_w15_device_policy_test.dart:206-223`. Immediately after the public `updateStoreProfile` call disables negative cash, it directly queries the typed `settings` row for `store_profile_v5` and asserts the persisted `allowNegativeCashBalance` value is false, before reload. The existing test then rehydrates the policy and exercises `AccountingService.ensureCashOutflowAllowed`, which denies an outflow above the seeded drawer balance.

This ties the exact durable profile value to the receiving cash policy hook. No accounting postings or successful beyond-policy debit are claimed; remains PARTIAL / NOT_RUN pending independent review.
