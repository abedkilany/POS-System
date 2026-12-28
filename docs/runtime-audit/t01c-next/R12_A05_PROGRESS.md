# R12 A05 progress

Baseline: `b5c50cf11066e93183f8785e5acc64b9dfb48516`  
Architect branch: `audit/t01c/next/r12-a05`  
Workers: W1–W3, `gpt-6-luna` / High

All evidence below is static or authored test evidence. No test, analyzer, build, app, or Actions execution is claimed. No real database was accessed.

## Reviewed candidates

| Task | Result | Candidate |
| --- | --- | --- |
| R12-E1-01 | Accepted static startup ordering and sync-handoff witness | W1 commit `525ad754f24453fcc0573af4094c0b237be786ec` |
| R12-E1-02 | Accepted isolated SQLite persistence/reopen witness | W1 commit `4657e2e7255e9fab524384cc2badd1b0ed5fc962` |
| R12-E1-04 | Accepted bounded static shutdown boundary witness | W1 commit `360ad7d` |
| R12-E1-05 | Accepted static no-database guard witness | W1 commit `8f24428` |
| R12-E1-06 | Accepted isolated SQLite startup/cutover witness | W1 commit `733209c` |
| R12-E1-07 | Accepted failure-boundary witness only; reversal and sync axes remain blocked | W1 commit `6a2dee1` |
| R12-E2-01 | Accepted static local backup schedule, encrypted payload and flush witness | W2 commit `26f1d049da7318211713d335cec54a4b5c02d5df` |
| R12-E2-03 | Accepted static generation-serialized local→Drive startup queue candidate | W1 owner integration commit `9f8d4382301181b35353523a4a22078b89c7b6cb` |
| R12-E2-04 | Accepted deterministic due-time and file-backed restart/reconciliation candidate | W2 commit `93a14f2` |
| R12-E2-05 | Accepted automatic daily retry reconciliation and cadence completion candidate | W2 commit `a093e4b` |
| R12-E2-06 | Accepted manual-backup failure-atomicity repair and isolated failure witness; retry idempotency remains open without stable request identity | W2 commit `0eff387` |
| R12-E2-07 | Accepted Drive settings serialization and rollback candidate with isolated failure witness | W2 commit `8abed62` |
| R12-E2-08 | Accepted Drive disconnect failure-boundary candidate and restored enabled UI witness | W2 commit `21a92ea` |
| R12-E2-09 | Accepted isolated Drive backup multipart upload/re-list candidate | W2 commit `4a170ad` |
| R12-E2-10 | Accepted stable manual operation ID and provider reconciliation candidate | W2 commit `5f670f7` |
| R12-E3-05 | Accepted source repair and isolated test candidate for preserving unselected app identity. Full task remains open: cross-module/reversal policy boundary and sync receiver/readback evidence are not established. | W3 commit `9380aa0` |

## Blockers and pending ownership

| Task | Status | Reason |
| --- | --- | --- |
| R12-E1-03 | Blocked | Persistence rollback defect is in A04-W1-owned `lib/data/app_store_persistence_sync_core_outbox.dart`; no edit or runtime claim. |
| R12-E1-07 reversal/sync and R12-E1-08 | Blocked | D09 lacks an approved inverse/preimage policy and exact sync receiver/readback contract for the Phase 4 and accounting-classification paths. |
| R12-E1-09 / E1-10 / E1-11 | Blocked | Irreversible startup migrations discard legacy stock, duplicate active cost rows, or default preimages without approved post-commit recovery policy. |
| R12-E2-02 | Blocked | Checkpoint retry lacks a stable request identity; caller is A06-W1-owned. Do not deduplicate by time. |
| R12-E2-06 retry idempotency | Blocked | In-flight tap coalescing does not establish a stable identity for replay after completion. |
| R12-E3-06 | Blocked | Merge API exists but no indexed Settings merge route or approved action permission/authorization semantics; D06 prohibits inventing a new UX. Retry witness remains NOT_RUN. |
| R12-E3-01 | Blocked | Durable tombstone cleanup defect is in A03-W1-owned persistence maintenance code. |
| R12-E3-03 / E3-04 | Blocked | Retired Direct client is not a compatible transport; A04 contract/transport work is required. |
| R12-E3-07 / E3-09 / E3-10 / E3-11 | Blocked | D07 has no reset replay identity, audit mutations lack shared transactional enqueue/rollback, and generic SQL has no safe replay identity. |

## Active tasks

- W1: queue exhausted after E1-11; no further eligible task.
- W2: queue exhausted after E2-10; no further eligible task.
- W3: queue exhausted after E3-11; no further eligible task.

Keep execution states `NOT_RUN`. Central ledger and shared indices are not modified here.
