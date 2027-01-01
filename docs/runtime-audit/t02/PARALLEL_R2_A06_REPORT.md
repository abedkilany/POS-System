# T02 Round 2 — A06 independent re-review

## Scope and disposition

- Repository: `abedkilany/POS-System` (Ventio Old)
- Branch: `audit/t02/parallel-r1-a06`
- R2 baseline: `f0724fbea8f00c5f09c79789df8b00099dd7b70a` (the pinned A06 R1 submission)
- Central quality gate read in full from `audit/t02/review-wave01` at `docs/runtime-audit/t02/PARALLEL_R1_CENTRAL_QUALITY_GATE.md`; it was not merged or copied to this branch.
- Scope: all 457 A06 assignments, rechecked against cited production and witness ranges with extra attention to backup/restore, updates/settings, admin routes, current API signatures, transaction injection, permissions and durable retry effects.
- R2 evidence rows: 457; unique assigned IDs: 457; unreviewed: 0; all execution values: `NOT_RUN`.

## Old and new classifications

| R1 disposition | R2 disposition | Requirements |
|---|---|---:|
| `REVIEWED_VALID_NOT_RUN` | `REVIEWED_VALID_NOT_RUN` | 431 |
| `REVIEWED_VALID_NOT_RUN` | `REVIEWED_DEFECT_NOT_RUN` | 2 |
| `REVIEWED_DEFECT_NOT_RUN` | `REVIEWED_DEFECT_NOT_RUN` | 11 |
| `REVIEWED_INCONCLUSIVE_NOT_RUN` | `REVIEWED_INCONCLUSIVE_NOT_RUN` | 13 |
| **Total** | | **457** |

Cross-round reconciliation: 431 of the 433 R1-valid cases remain valid; 2 move from valid to defect (`AUX-012.failure_atomicity`, `AUX-013.retry_idempotency`) for newly traced production findings D005/D006. Settings shortcuts and barcode feedback remain valid as local device preferences: their witness actor has settingsView but lacks settingsManage; the audited path is local-only and does not mutate/sync shared store settings. All 11 R1-defect cases remain defects, and all 13 R1-inconclusive cases remain inconclusive. `AUX-001.permissions` remains valid, but its production reference was corrected from the maintenance refresh service to the actual Quick Recheck permission UI at `maintenance_page_split_02.dart:761-765,822-827`, as the gate identified. `AUX-023.restart` now points to the actual omitted-argument call at `subscriber_reset_restart_test.dart:64-69` rather than the stale R1 range. The evidence CSV records both old and new status on every row and gives the R2 basis and any correction or retained uncertainty.

## Confirmed defect roots

| R2 root | Affected requirements | Finding |
|---|---|---|
| `R2-A06-D001` | `AUX-002.permissions`, `AUX-031.permissions`, `AUX-034.permissions` (3) | Witness mismatch: the update widget and `_check`/`_downloadUpdate` require `settingsManage`; the selected settings-view witnesses expect the update actions enabled. This is a policy expectation mismatch, not a demonstrated runtime result. |
| `R2-A06-D002` | `AUX-015.concurrency`, `AUX-015.retry_idempotency` (2) | Production durable side effect: product-cost repair increments product version, stamps update/device fields and returns a product update mutation for each eligible positive-balance product even where no repairable batch cost changed. Repeated/no-op repair therefore creates product and sync effects beyond repaired-batch counters asserted by the selected witness. |
| `R2-A06-D003` | `AUX-022.failure_atomicity` (1) | Witness injection gap: the test stubs `pg.Pool.prototype.query`; the deletion route runs inside `withTransaction`, which uses a connected `PoolClient` and `client.query`. The injected failure is not shown to reach the target transaction, so generic 500/empty-deletion assertions do not establish rollback. This is not a production rollback defect finding. |
| `R2-A06-D004` | `AUX-023.concurrency`, `.invalid_boundary`, `.normal`, `.permissions`, `.restart` (5) | Witness/API mismatch: `createAdminPasswordReset` requires named `requestId`; each selected Dart test call omits it. The current admin UI supplies it. These witness calls do not compile against the present signature and cannot establish their selected behavior. |
| `R2-A06-D005` | `AUX-012.failure_atomicity` (1) | Production failure atomicity: automatic backup writes directly to the final daily `.vtb`, then verifies it. A failed/interrupted write may leave an invalid final artifact; same-day retry rejects and preserves that artifact, preventing completion for that date. The selected witness fails before artifact creation at directory setup, so it misses this path. |
| `R2-A06-D006` | `AUX-013.retry_idempotency` (1) | Production retry/idempotency: after a checkpoint archive is published, an injected audit failure leaves its operation ID pending but does not persist `_lastCheckpointOperationKey`. Retrying reuses that operation ID, while the archive writer treats the existing deterministic filename as a collision and emits `_1.vtb`. The selected witness expects same path/bytes and one artifact after retry/reopen. |

There are **6 defect roots affecting 13 requirements**, not 13 distinct root defects. All remain `NOT_RUN`.

## Inconclusive requirements retained

- `AUX-075` — all 10 axes (`concurrency`, `cross_module`, `failure_atomicity`, `invalid_boundary`, `normal`, `permissions`, `physical_reads_writes`, `restart`, `retry_idempotency`, `sync`). The selector routing remains ambiguous: current monitoring calls device listing and local registry adoption, while selected legacy Direct witnesses concern repair or retired-route no-op behavior. The expected behavior cannot be resolved from these sources.
- `SET-012.invalid_boundary` — selected witness concerns document numbering input, not the described printer/document-output invalid input.
- `SET-016.invalid_boundary` — witness covers a successful drawer link and does not assert the invalid boundary.
- `SET-016.restart` — witness does not close/reopen SQLite or a fresh store.

These 13 remain `REVIEWED_INCONCLUSIVE_NOT_RUN`; none is represented as newly valid or executed.

## Review notes and limits

The assigned function groups and their R1 case-specific assertions were re-opened through their recorded production and witness locations; the R1 report and central gate supplied context, not runtime evidence. High-risk backup/restore review covered after-login backup creation and verification, local backup locking/failure/reuse/restart, recovery checkpoints, backup verification, and restore publication. Update and admin review covered current action gates, failure preservation, physical readback/restart witnesses, subscriber receipts/deletion transaction, and password-reset API calls. A static citation reconciliation checked file existence and explicit line-range bounds for all 457 evidence rows. The checkout's `lib`, `test`, and `server_api` trees have no diff from the assigned base, so the R2 review evaluated the same pinned implementation and witnesses rather than a changed application tree.

Review remained static. No Tests, Analyzer, Build, app, Actions, or runtime database operation was run. Windows-gated update paths remain runtime-unverified. `REVIEW_REGISTER.csv`, Main, app code and tests were not edited. This is the A06 evidence submission only; central reconciliation and acceptance remain with the central reviewer.

## Reconciliation

- Exact A06 assignment rows: 457; R2 rows: 457; duplicate IDs: 0; out-of-scope IDs: 0; missing assignments: 0.
- R1 statuses and R2 statuses reconcile to 431 valid, 13 defect, and 13 inconclusive; all 457 execution values are `NOT_RUN`.
- Six unique R2 defect IDs are used; defect IDs and affected-case counts are kept distinct.
- No files outside `PARALLEL_R2_A06_EVIDENCE.csv` and this report are part of the R2 submission.
