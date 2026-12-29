# A05 T01c R17 handover

## Branch and workers

- Repository: `abedkilany/POS-System`
- Base: `c01d2d6bfcadfc00e4d51df84af9733cfa06044f`
- Branch: `audit/t01c/next/r17-a05`
- Workers: W1, W2, and W3 were real delegated workers configured as `gpt-6-luna` with `high` reasoning. Their assignments were sequential per lane and reviewed before the next key.
- Lane totals: W1 14/14, W2 14/14, W3 13/13. All 41 assignment IDs are in [A05_PROGRESS.csv](A05_PROGRESS.csv).
- Pre-handover remote head: `463292f4b93ee10c9a68c9529bc1a03efe56c53d`. The final documentation commit and exact remote head are reported after push.

## Reviewed disposition summary

The A05 progress ledger proposes 11 `SOURCE_READY`, 25 `PARTIAL`, 4 `BLOCKED`, and 1 `OWNER_DECISION`. These are A05 review dispositions only; the central ledger was not edited. All 41 executions remain `NOT_RUN`.

The source repairs made in scope are:

- Local automatic backup accepts a deterministic timestamp and writes its archive/marker using the same timestamp.
- Post-restore Host sync now routes through the configured active Direct engine and gates overlapping calls; its trace reports invocation/return rather than claiming remote completion.
- Recovery identity persistence is completed before publishing the new identity in memory.
- Local manual backup persists an operation receipt across ambiguous archive writes and reconciles a valid existing artifact on retry.
- Manual Drive backup persists a command ID, attaches it as Drive `appProperties`, and looks up an existing provider artifact before retrying after a lost response.

The ledger describes each witness, test selector, source hash, commit, axis fit, and remaining gap. No passing result is claimed.

## Owner and route blockers

- **A04, AUX-077.concurrency / cross_module / failure_atomicity / sync:** the mounted Settings Direct pairing-status route still builds the retired client and cannot reach a controlled status service. The patch requests in [A05_A04_PATCH_REQUESTS.md](A05_A04_PATCH_REQUESTS.md) map each exact boundary and ask A04 for the active route seam, owner contract, and corresponding controlled witness. These four keys remain blocked.
- **Security/permissions owner, AUX-077.permissions:** the current `syncView` actor can reveal a stored Direct pairing code without `syncManage`. The route witness records that behavior and exact persisted preimages. The policy owner must confirm the allowed read grant before a permission gate is proposed; no behavior was changed.
- **A03 cleanup owner, AUX-004:** the failure, physical-write, and reversal evidence expose the typed-table persistence gap. The restart witness confirms the tombstone reload behavior. The exact A03 request is in the evidence and assignment row.
- **A05 reset-operation owner / A03 shared Settings reviewer, SYS-008:** the final reset witness injects a late product write failure and observes rotated runtime/durable identity beside byte-identical durable product data. [A05_A03_PATCH_REQUESTS.md](A05_A03_PATCH_REQUESTS.md) requests one transaction or an explicit compensation path and success UI only after commit. This key remains partial until the reset contract is repaired and reviewed.
- **Direct snapshot cache:** AUX-070.cross_module proves an already-open peer snapshot can remain stale after a selected restore. The A04 cache invalidation request is in [A05_A04_PATCH_REQUESTS.md](A05_A04_PATCH_REQUESTS.md).
- **Controlled-peer limits:** SYS-005, AUX-070.sync, and SYS-002.sync use controlled relays or already-authenticated scripted sessions. They establish the tested request, durable local apply, and simulated ACK behavior only; pairing, cryptographic handshake, real network behavior, and live peer ACK are not claimed.
- **Replay limits:** checkpoint, restore, Drive, reset, and entitlement cases retain `PARTIAL` where evidence shows duplicate effects or leaves remote deduplication/token rotation unobserved. See each progress row.

## Process notes

- W2-07's SYS-005.sync witness was committed with W2-06's reversal witness in `48abdad`; it was reviewed immediately after that push before W2 received its next key.
- Each reviewed batch was pushed with `[skip ci]`. No force push, PR, merge to `main`, or central-ledger edit occurred.
- No Tests, Analyzer, Build, app, or Actions were run. `git diff --check` was used for whitespace only.
- Resume point: all 41 A05 keys have a reviewed delivery. The remaining follow-up is central review/integration of this branch and its explicit owner requests; execution is still NOT_RUN.
