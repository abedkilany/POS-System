# A04 — T01c R17 handover

## Delivery

- Repository: `abedkilany/POS-System`
- Branch: `audit/t01c/next/r17-a04`
- Base: `c01d2d6bfcadfc00e4d51df84af9733cfa06044f` (R17 architect assignment commit)
- Code/witness head immediately before this report batch: `14f4ca0`
- Queue: 40/40 keys received, individually reviewed, corrected where needed, and delivered. W1=14, W2=13, W3=13.
- Workers: three actual delegated workers, `gpt-6-luna` with `high` reasoning effort (Luna 6 High).
- Every authored witness remains `NOT_RUN`. No Test, Analyzer, Build, application, or Actions were run. No central ledger, PR, or main branch was changed.
- Every reviewed task, prior status, proposed disposition, source/test SHA-256, selector and line, delivery commit, evidence rationale, and remaining gap is listed in `A04_PROGRESS.csv`.

## Work by lane

- **W1 (14/14):** automatic LAN and Direct controller overlap, late ACK failure, permissions, invalid peer configuration, queue/event storage, Direct replay, cross-module Customer receipt, scheduled retry, and full LAN retry/sync across Host restart.
- **W2 (13/13):** LAN and Direct pairing invalid/normal/permission/replay/snapshot routes, Sync Now failure, and Host transfer request/approval failure and replay.
- **W3 (13/13):** automatic LAN ACK/cross-module boundaries, Direct Host listener retry and peer commands, Direct setup concurrency/snapshot success and failure, Host activation, Direct pairing-code creation, local clear/configuration, and LAN revocation reset/replay.

## Open source-owner work and evidence limits

- `SYS-018.failure_atomicity`, `SYS-018.retry_idempotency`, `SYS-019.failure_atomicity`, and `SYS-019.retry_idempotency` expose split or duplicate transfer/approval writes in `app_store_identity_users.dart`. A04 did not edit the identity/outbox implementation. The exact request is to add a transaction API that persists transfer request/approval state, sync events, pending rows, queue rows, and sequence together; stage memory until commit; and use stable same-intent IDs so request/approval retries do not append duplicate commands. The owner must integrate and review this patch before these cases can move beyond `PARTIAL`.
- `SYS-020.failure_atomicity` reproduces a Direct activation ACK followed by a local identity persistence failure: runtime becomes Host while durable identity remains Client and the approval marker/outbox remain. The same identity/outbox owner must transactionally commit Host identity, approval-marker clearing, three transfer events, pending rows, queue entries, and sequence, then publish memory only after commit. The witness is `PARTIAL` pending that integration.
- `SYS-044.failure_atomicity` and `SYS-044.retry_idempotency` show a LAN wipe ACK can precede a failed local reset and a repeated wipe response rotates the standalone device ID again. No stable revocation command ID or durable Client receipt exists in the current exchange. The Host/Client contract needs a stable command ID bound to store/branch/device, durable receipts, idempotent ACK handling, and reset+receipt commit semantics. These cases remain `PARTIAL` pending owner integration.
- `SYS-022.retry_idempotency` proves two successful Direct pairing-code creation requests produce two distinct codes, but active backend code cardinality and whether each user action is a new intent remain unknown; `PARTIAL`.
- `SYS-023.sync` verifies the Settings clear action’s local queue cleanup and identity preservation. That action sends no peer event or ACK, so peer sync remains uncovered; `PARTIAL`.
- `SYS-040.sync` verifies persisted Client Direct configuration only. It does not establish an active peer event/ACK; `ENVIRONMENT` / `PARTIAL`.
- Other controlled witnesses record their exact transport substitutions and restart gaps in `A04_PROGRESS.csv`; they make no runtime pass claims.

## Resume point

All 40 A04 keys have a reviewed witness or a precise owner/environment gap. Next work is central review of the proposed dispositions and integration of the identity/outbox and revocation receipt patches above. Do not treat any witness as executed evidence until a separately authorized execution pass occurs.
