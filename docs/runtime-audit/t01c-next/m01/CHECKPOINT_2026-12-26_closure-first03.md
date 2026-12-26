# M01 closure-first checkpoint — 2026-12-26, batch 3

## Proposals sent for central review

Seven keys now have exact manager ACCEPTED_NOT_RUN proposals on this branch:

- `SAL-016.restart` — existing SalesPage + SQLite-reopen witness (`92574bfb`).
- `CSH-012.failure_atomicity` — rejected customer-ledger receipt print preserves voucher and cash-ledger rows (`b2e4c6ed`).
- `AUX-074.invalid_boundary` — legacy foundation values are repaired and independently queried (`d12ef6ca`).
- `DLV-004.concurrency` — overlapping delivery-note print intents preserve the persisted note (`3aa5e7aa`, blob provenance clarified at `1abe09a1`).
- `SAL-004.physical_reads_writes` — clear-cart owner action changes only transient state, with direct durable/sync snapshots (`e3075719`).
- `EXP-011.concurrency` — overlapping expense print intents preserve the exact persisted expense (`98ab08c4`).
- `EXP-010.concurrency` — overlapping expense statement dispatch preserves exact persisted expense fields (`5ce42072`).

Full per-key evidence, source/test revisions, selectors, fixture assertions and hashes are in the corresponding `PROPOSAL_*.json` files. These are proposals for independent review only; execution is NOT_RUN and the central ledger remains unchanged.

## Scope status

Pinned central baseline `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`: 791 accepted of 899 M01 keys; 108 open (42 PARTIAL, 51 MISSING, 15 BLOCKED). The seven proposals are not counted as accepted. W1 has published dispositions for all 23 keys; W2 has published dispositions for the exact 30-key assignment and corrected its out-of-scope review of already accepted `ACC-019.reversal`. W3 has a NOT_RUN disposition index for all 54 keys and is continuing closure-first review.

## Latest verified refs and limits

- Manager: `5ce42072524cd1914d862a4513be55e49ed60b27`
- W1: `aeac055875250685385fd03b9e279c19230dc5b3`
- W2: `fc1a405bb289ccdc7f1cccb07274ed682f4440a6`
- W3: `4e8e67bb4282769ddc7add2ec251e4dee959480c`

All refs are existing branches; no force push or merge occurred. No test, analyzer, build, app, or Actions execution occurred, and no production code or central ledger changed. The owner questions for `ACC-020.invalid_boundary` and `ACC-014.reversal` are grouped in the existing issue comment and remain pending. W1/W2 worker tasks are complete; W3 remains active. `gpt-6-luna/high` was selected because it is listed as available; actual per-worker runtime receipts remain unverified. T01c remains open.
