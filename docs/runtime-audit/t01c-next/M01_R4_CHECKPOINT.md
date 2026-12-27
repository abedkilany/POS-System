# M01 R4 execution checkpoint

Protocol: `R10_EXECUTION_PROTOCOL.md` at `ca70c8a96c23209604fcbdfbe91495d8e868286a`.
Assignment snapshot: `R10_EXECUTION_ASSIGNMENTS.csv` source snapshot `f70b49f1e52d7165e42d352fc64e47aff15f1285`.
Branch: `audit/t01c/next/arch-m01-r4`, created from central R10 head `ca70c8a96c23209604fcbdfbe91495d8e868286a`.

All entries below remain `NOT_RUN`. This sub-batch does not promote ledger status. Existing runtime evidence is cited as a pinned candidate only. No application code or central ledger was changed.

## Sub-batch 1: assignment rows 1–8

| Seq | Requirement | Reviewed candidate / result | Revision and SHA-256 | Next |
| ---: | --- | --- | --- | --- |
| 1 | `PUR-001.retry_idempotency` | `test/runtime_audit_w02_purchase_gap_cases_test.dart`, `workstation suppresses a second in-flight draft submission` (line 193). It proves the workstation route suppresses the second callback and leaves one draft. The indexed dialog create route is separate and has no equivalent in-flight guard; keep PARTIAL and refer the unguarded route as a specific gap. | R10 base `ca70c8a96c23209604fcbdfbe91495d8e868286a`; `e97e94f7a832d0157e2a73d974164e18c0f0b88a19cccb0ac4243e1321a7f9d5` | 2 |
| 2 | `ACC-008.retry_idempotency` | `test/runtime_audit_w04_cash_cheque_behavior_test.dart`, `concurrent cash location retries with one code leave one location` (line 780). Two same-code submissions are observed; SQL finds one active location. Linked-account/default failure behavior is outside this witness. | R4 source commit; test file SHA-256 below | 3 |
| 3 | `ACC-010.retry_idempotency` | `test/runtime_audit_w04_cash_cheque_behavior_test.dart`, `concurrent payment account creation retries keep one account record` (line 1464). SQL observes one named account and one active default. | R4 source commit; test file SHA-256 below | 4 |
| 4 | `ACC-012.failure_atomicity` | Added `cheque settlement and bounce roll back status when audit write fails` (line 1102) in `test/runtime_audit_w04_cash_cheque_behavior_test.dart`. Injects `accounting_audit_log` failure after the status update and asserts pending status/no event. Source at `accounting_service_cash_transfers.dart` updates the cheque before the separately awaited audit write; central repair referral required. | `035a73a335acf6e870b8ac03ae5e7ed43e494012`; test file SHA-256 below | 5 |
| 5 | `ACC-013.failure_atomicity` | Same focused test at line 1102 covers bounce and asserts no note/status mutation when its audit append fails. The same separate-write source boundary applies; central repair referral required. | `035a73a335acf6e870b8ac03ae5e7ed43e494012`; test file SHA-256 below | 6 |
| 6 | `ACC-014.reversal` | `test/runtime_audit_w03_accounting_behavior_test.dart`, `closed period blocks reversal without changing the original journal` (line 1000). It checks rejection and unchanged original state; it does not prove a successful compensating journal or equal-and-opposite balance. Keep PARTIAL. | R10 base `ca70c8a96c23209604fcbdfbe91495d8e868286a`; `7ddf77d2cc5e5a41115ac4f2b44f765cfb6b8f271fba6a337b9b60b5fece9c5c` | 7 |
| 7 | `ACC-016.retry_idempotency` | `test/runtime_audit_w03_accounting_behavior_test.dart`, `default VAT setting enforces permissions, clamps boundaries and persists repeat updates` (line 1159). It repeats an identical update, reads the setting row, checks one row, and overlaps two supported values. No separate tax-profile CRUD is claimed. Keep PARTIAL. | R10 base `ca70c8a96c23209604fcbdfbe91495d8e868286a`; `7ddf77d2cc5e5a41115ac4f2b44f765cfb6b8f271fba6a337b9b60b5fece9c5c` | 8 |
| 8 | `AUX-074.reversal` | `test/runtime_audit_w03_accounting_behavior_test.dart`, `foundation initialization recovers after an aborted default account seed` (line 1307). It asserts rollback of initial seed rows and successful retry; this is recovery evidence, not a compensating reversal. Preserve PARTIAL and request central classification review for the axis mapping. | R10 base `ca70c8a96c23209604fcbdfbe91495d8e868286a`; `7ddf77d2cc5e5a41115ac4f2b44f765cfb6b8f271fba6a337b9b60b5fece9c5c` | 9 |

`test/runtime_audit_w04_cash_cheque_behavior_test.dart` SHA-256 for this sub-batch: `cae11b1617d7ab4a8f1da4fc63899d72f87d43f8f595f844f57f9fadddda9773`.

## Batch position

Sub-batch 1 is committed. The next assigned ID is `EXP-001.failure_atomicity` (assignment row 9). After rows 9–17, proceed to rows 18–20 and record the specific source/policy referrals without pausing the queue. No tests, analyzer, build, application, or Actions were run.
