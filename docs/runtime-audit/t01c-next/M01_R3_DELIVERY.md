# M01 R3 Delivery Report — R10 execution on R4 branch

## Delivery context

- Repository: `abedkilany/POS-System`
- Branch: `audit/t01c/next/arch-m01-r4`
- R10 protocol base: `ca70c8a96c23209604fcbdfbe91495d8e868286a`
- Assignment snapshot: `f70b49f1e52d7165e42d352fc64e47aff15f1285`
- Scope: all 72 M01 assignments in the pinned R10 assignment file.
- Execution: all checks remain `NOT_RUN`; this report does not claim acceptance.
- No application code or central ledger was edited. No tests, analyzer, build, application, or GitHub Actions were run. No PR was opened. All commits were pushed with `[skip ci]`.

## Per-requirement disposition

Each checkpoint row contains the detailed evidence selector/source path, pinned revision or SHA-256 where applicable, limitation, and central referral. “Candidate” means reviewable evidence exists but has not been run or centrally accepted. “Partial” records the remaining proof boundary. “Gap referred” records a concrete source/API deficiency.

| Seq | Requirement | Review result | Evidence / blocker pointer |
| ---: | --- | --- | --- |
| 1 | `PUR-001.retry_idempotency` | PARTIAL — in-flight workstation witness; unguarded dialog route referred; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 1, row 1 |
| 2 | `ACC-008.retry_idempotency` | CANDIDATE — same-code concurrency; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 1, row 2 |
| 3 | `ACC-010.retry_idempotency` | CANDIDATE — repeated account creation; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 1, row 3 |
| 4 | `ACC-012.failure_atomicity` | DEFECT REFERRED — audit failure after cheque status write; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 1, row 4 |
| 5 | `ACC-013.failure_atomicity` | DEFECT REFERRED — audit failure after bounce status write; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 1, row 5 |
| 6 | `ACC-014.reversal` | PARTIAL — closed-period rejection only; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 1, row 6 |
| 7 | `ACC-016.retry_idempotency` | PARTIAL — repeat setting persistence, not separate CRUD; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 1, row 7 |
| 8 | `AUX-074.reversal` | PARTIAL — seed recovery, not reversal; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 1, row 8 |
| 9 | `EXP-001.failure_atomicity` | DEFECT REFERRED — expense memory/outbox changes before failed save; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 2, row 9 |
| 10 | `EXP-009.reversal` | CANDIDATE — linked refund reversal and balanced journal; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 2, row 10 |
| 11 | `PUR-014.retry_idempotency` | CANDIDATE — two PDF print dispatches observed; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 2, row 11 |
| 12 | `SAL-004.restart` | CANDIDATE — cleared draft restart; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 2, row 12 |
| 13 | `SAL-014.permissions` | CANDIDATE — view-only permission; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 2, row 13 |
| 14 | `SAL-015.physical_reads_writes` | CANDIDATE — transient cart vs persisted stock; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 2, row 14 |
| 15 | `SAL-019.cross_module` | CANDIDATE — invoice share dispatch and data nonmutation; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 2, row 15 |
| 16 | `SAL-019.restart` | CANDIDATE — share from reopened sale; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 2, row 16 |
| 17 | `SAL-019.retry_idempotency` | PARTIAL — repeat share dispatch, external completion outside witness; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 2, row 17 |
| 18 | `ACC-012.reversal` | GAP REFERRED — no cheque reversal route; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 3, row 18 |
| 19 | `ACC-012.sync` | GAP REFERRED — cheque snapshot collection omitted; scoped test authored; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 3, row 19 |
| 20 | `ACC-013.reversal` | GAP REFERRED — no bounce reversal route; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 3, row 20 |
| 21 | `ACC-013.sync` | GAP REFERRED — cheque snapshot collection omitted; scoped test covers bounced state; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 3, row 21 |
| 22 | `ACC-017.reversal` | GAP REFERRED — no fixed-asset reverse route; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 3, row 22 |
| 23 | `ACC-017.sync` | GAP REFERRED — fixed_assets omitted from snapshot/delta map; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 4, row 23 |
| 24 | `ACC-018.reversal` | GAP REFERRED — depreciation journal reversal does not compensate schedule/book value; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 4, row 24 |
| 25 | `ACC-018.sync` | GAP REFERRED — fixed_asset_depreciation omitted from snapshot/delta map; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 4, row 25 |
| 26 | `AUX-029.failure_atomicity` | PARTIAL — startup recovery normal path, no injected recovery failure; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 4, row 26 |
| 27 | `AUX-030.concurrency` | PARTIAL — shared Direct trace has no operation isolation; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 4, row 27 |
| 28 | `AUX-030.failure_atomicity` | DEFECT REFERRED — supplier memory/outbox mutate before failed save; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 5, row 28 |
| 29 | `AUX-030.restart` | PARTIAL — trace is in-memory and not restart-restored; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 5, row 29 |
| 30 | `AUX-030.retry_idempotency` | PARTIAL — repeated supplier save emits another sync change; no dedup key; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 5, row 30 |
| 31 | `AUX-068.failure_atomicity` | PARTIAL — transactional backfill source, no cross-document failure witness; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 5, row 31 |
| 32 | `AUX-068.reversal` | GAP REFERRED — no compensating route for persisted backfill; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 5, row 32 |
| 33 | `CSH-001.reversal` | GAP REFERRED — no open-drawer reversal/compensation; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 6, row 33 |
| 34 | `CSH-002.reversal` | GAP REFERRED — no closed-shift reopen/compensation; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 6, row 34 |
| 35 | `CSH-011.calculation` | PARTIAL — shift PDF mode/output witness, no extracted totals; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 6, row 35 |
| 36 | `CSH-012.calculation` | PARTIAL — receipt PDF source witness, no extracted amount/reference; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 6, row 36 |
| 37 | `CUS-007.calculation` | PARTIAL — statement route/date bounds and traced arithmetic, no output extraction; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 6, row 37 |
| 38 | `CUS-007.concurrency` | PARTIAL — immutable captured ledger copy; overlapping print outputs unobserved; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 7, row 38 |
| 39 | `CUS-007.retry_idempotency` | PARTIAL — repeated statement dispatch can duplicate external output; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 7, row 39 |
| 40 | `CUS-008.calculation` | PARTIAL — report filters/sort/total source contract; no dispatched value extraction; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 7, row 40 |
| 41 | `CUS-008.retry_idempotency` | PARTIAL — in-flight report guard only; later retry dispatch unobserved; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 7, row 41 |
| 42 | `DLV-004.retry_idempotency` | PARTIAL — per-note in-flight print guard, retry after completion can print again; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 7, row 42 |
| 43 | `EXP-010.calculation` | PARTIAL — expense statement route/filter source, no rendered total extraction; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 8, row 43 |
| 44 | `EXP-010.retry_idempotency` | PARTIAL — repeat read-only print can dispatch again; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 8, row 44 |
| 45 | `EXP-011.calculation` | PARTIAL — selected expense/profile routed, no rendered amount extraction; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 8, row 45 |
| 46 | `EXP-011.retry_idempotency` | PARTIAL — no per-expense print guard/replay token; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 8, row 46 |
| 47 | `EXP-012.concurrency` | GAP REFERRED — draft expense edit has no expected version and mutates before save; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 8, row 47 |
| 48 | `EXP-012.failure_atomicity` | GAP REFERRED — catalog memory + two-key save not atomic; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 9, row 48 |
| 49 | `EXP-013.failure_atomicity` | GAP REFERRED — category create has no rollback on split-key failure; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 9, row 49 |
| 50 | `EXP-014.failure_atomicity` | GAP REFERRED — category edit/rename mutates memory before split-key save; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 9, row 50 |
| 51 | `EXP-015.concurrency` | GAP REFERRED — category catalogs can overwrite via concurrent full-key saves; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 9, row 51 |
| 52 | `EXP-015.failure_atomicity` | GAP REFERRED — category archive/delete has no failed-save rollback; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 9, row 52 |
| 53 | `EXP-015.retry_idempotency` | PARTIAL — local repeat delete no-ops; split-key replay not proven; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 10, row 53 |
| 54 | `EXP-016.failure_atomicity` | GAP REFERRED — type create has no rollback on split-key failure; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 10, row 54 |
| 55 | `EXP-017.failure_atomicity` | GAP REFERRED — type edit mutates memory before save; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 10, row 55 |
| 56 | `EXP-018.concurrency` | GAP REFERRED — type catalogs can lose updates across dialog copies; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 10, row 56 |
| 57 | `EXP-018.failure_atomicity` | GAP REFERRED — type delete/archive has no failed-save rollback; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 10, row 57 |
| 58 | `EXP-018.retry_idempotency` | PARTIAL — repeat type delete no-ops; retry after failed save unproven; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 11, row 58 |
| 59 | `PUR-014.calculation` | PARTIAL — repeated print dispatch witness; exact PDF arithmetic unextracted; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 11, row 59 |
| 60 | `SAL-013.calculation` | PARTIAL — sale PDF dispatched; monetary fields not extracted; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 11, row 60 |
| 61 | `SAL-019.calculation` | PARTIAL — share PDF dispatch/data nonmutation; monetary fields not extracted; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 11, row 61 |
| 62 | `SUP-006.calculation` | PARTIAL — supplier statement routes shared ledger; arithmetic output unextracted; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 11, row 62 |
| 63 | `ACC-002.retry_idempotency` | CANDIDATE — injected audit failure then one successful account update retry; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 12, row 63 |
| 64 | `AUX-060.invalid_boundary` | PARTIAL — null/non-SQLite guard traced; malformed/future cursor boundaries untested; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 12, row 64 |
| 65 | `DLV-003.retry_idempotency` | CANDIDATE — concurrent same-ID deletion yields one tombstone/event; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 12, row 65 |
| 66 | `EXP-001.retry_idempotency` | PARTIAL — same-ID expense edits exist; replay cardinality unproven; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 12, row 66 |
| 67 | `PUR-004.retry_idempotency` | PARTIAL — receive variants lack stable-intent post-completion replay proof; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 12, row 67 |
| 68 | `PUR-005.concurrency` | CANDIDATE — concurrent same-draft receive posts stock/journal once; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 13, row 68 |
| 69 | `PUR-005.retry_idempotency` | CANDIDATE — received state makes later same-ID receive a no-op; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 13, row 69 |
| 70 | `PUR-012.concurrency` | CANDIDATE — distinct concurrent refund keys cannot spend entitlement twice; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 13, row 70 |
| 71 | `PUR-012.retry_idempotency` | CANDIDATE — same-key purchase-return refund replay creates one ledger/journal; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 13, row 71 |
| 72 | `SUP-002.retry_idempotency` | PARTIAL — supplier edit yields one durable row; identical replay/event count unproven; `NOT_RUN` | [M01_R4_CHECKPOINT.md](M01_R4_CHECKPOINT.md), sub-batch 13, row 72 |

## Completion and resume state

All 72 assigned requirements have a specific disposition in the checkpoint. Review gaps and source defects remain central-review items; they were not converted into acceptance or “not applicable.” The five `IMPLEMENTATION_DEFECT` cases assigned to the central architect were not taken into this M01 scope.

Current resume point: M01 assignment complete. Next step is independent central review of this branch and its checkpoint; do not run checks as part of this delivery. If work is reopened, begin with central review comments on the row-level referrals and partial witnesses, then respond only within this branch and the same M01 scope.

## Pushed execution batches

- Base `ca70c8a96c23209604fcbdfbe91495d8e868286a`
- Commits through prior checkpoint: `035a73a`, `9e9c8ff`, `11f61be`, `b98c316`, `5d2e76b`, `713f722`, `cd4a6ee`, `adb9ac2`
- R10 continuation checkpoint commits: `1389b7b`, `4f7028a`, `c841874`, `7a73eb8`, `a5a54b8`, `17b50e0`, `d5f12d1`, `ed257d4`, `16c0fc8`
- Final delivery report commit to follow.
