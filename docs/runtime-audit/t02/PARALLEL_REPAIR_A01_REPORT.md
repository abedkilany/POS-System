# A01 T02 Repair Status — post-F00

Base branch: `audit/t02/repair-a01`  
F00 source: `audit/t02/review-wave01` at `9b8ad2da187f922a98e99cca9b8c5e2b4a145b99`  
F00 merge: `28e6c1b9fbbf445e16c79392a741d320acd11594`  
Execution state: all cases `NOT_RUN`.

## F00 receipt and compatibility check

Merged the exact central F00 commit as the second parent of the repair branch. The previous A01 W13 and W14 commits remain ancestors and their changed witness files were preserved by the merge. The merge commit is pushed to `origin/audit/t02/repair-a01`.

Static check against the release contract found the needed top-level `_persistBusinessAndSync` boundary, in-transaction durable reads, and transaction-scoped audit writes available with unchanged existing call signatures. The new W11/W12 paths use that helper without an outer caller transaction, do not mutate cache or emit notifications from transaction callbacks, and publish domain state only after helper completion. W10 uses the existing SQLite transaction wrapper for the user row and session markers and refreshes the scalar mirror on rollback. No F00-owned/CENTRAL source, tests, index, central ledger, Main, or another owner's files were edited. No blocking compatibility issue was found by static inspection.

This is a source-level compatibility check only. No test, analyzer, build, app, or Actions execution was performed; no runtime or restart behavior is claimed verified.

## Case results

| Case | Prior classification | Current result | Evidence / remaining limit |
|---|---|---|---|
| SEC-002.failure_atomicity | Defect confirmed | Repair authored, NOT_RUN | W10 login commits user `lastLoginAt` and remember/active markers before publishing the in-memory session. Failure witness now checks prior cached and durable state, both scalar markers, and no observer notification. |
| SEC-004.concurrency | Defect confirmed | Repair authored, NOT_RUN | W11 serializes unkeyed writes and checks normalized username uniqueness against durable state in the transaction. Keyed routes remain on their existing path. Concurrency witness remains NOT_RUN. |
| SEC-004.failure_atomicity | Defect confirmed | Repair authored, NOT_RUN | User row, audit record and F00 event/queue/sequence share one transaction. Injected failure witness checks absent user and unchanged event rows. |
| SEC-005.failure_atomicity | Defect confirmed | Repair authored, NOT_RUN | Durable update state is reread in the transaction; cache publishes after commit. Failure witness compares prior cache, durable user fields, and exact event rows. |
| SEC-007.failure_atomicity | Defect confirmed | Repair authored, NOT_RUN | W12 role create rereads durable roles and uses the F00 transaction. Fault witness checks role absence and no event row. |
| SEC-008.failure_atomicity | Defect confirmed | Repair authored, NOT_RUN | W12 role update preserves built-in/system-role guards and persists role, audit and outbox atomically. Fault witness compares prior role and exact event rows. |
| SEC-001.normal | Defect confirmed | Witness repair retained, NOT_RUN | W13 supplies stable `requestId` and checks durable admin/host identity. |
| SEC-001.concurrency | Defect confirmed | Witness repair retained, NOT_RUN | W13 concurrent bootstrap attempts use distinct stable request IDs and assert one winner, one durable owner and one receipt matching the winner. |
| SEC-001.cross_module | Defect confirmed | Witness repair retained, NOT_RUN | W13 compares user state through the durable business store and host identity through durable settings. |
| SEC-001.restart | Defect confirmed | Witness repair retained, NOT_RUN | Existing W13 restart witness passes stable request identity and checks persisted bootstrap state; it was preserved across F00 merge. |
| SYS-025.failure_atomicity | Obsolete witness expectation | Witness correction retained, NOT_RUN | W14 asserts the exact preimage for all four durable markers and mirrors after injected failure, plus successful wipe-pending control. Production implementation was left unchanged. |

The machine-readable mapping and source/witness references are in `PARALLEL_REPAIR_A01_STATUS.csv`. `DEFECT_CONFIRMED` and `OBSOLETE_WITNESS_EXPECTATION` describe the prior R2/R3 review state; `REPAIR_AUTHORED_NOT_RUN` records authorship only and does not close a case.

## Ownership and policy

Changes are confined to A01-owned files: the security authentication and credential persistence parts, plus `test/runtime_audit_w16_security_accounts_test.dart`. Earlier W13/W14 witnesses remain intact. W22 stays pending under POLICY and is not changed or counted as complete.

No cases are claimed runtime-passed. Static review does not prove compilation, transaction behavior on the deployed SQLite runtime, listener behavior, restart recovery, or all concurrent interleavings. The central quality gate must review the authored repairs and witnesses before any closure.
