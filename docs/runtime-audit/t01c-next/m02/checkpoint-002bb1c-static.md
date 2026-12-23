# M02 static checkpoint from 002bb1c

This checkpoint is a source and declaration review only. No app code, test,
Analyzer, build, or Actions execution was performed. The reviewed manager head
was `002bb1cd5f04bec3b0d7f313fdf60b3e248ce6df` (launch base
`b621e7efb353d42f00a1fa99c1ae7e238adb425b`). The working tree was clean and
the local branch matched `origin/audit/t01c/next/m02/integration` at review
start.

## Historical replacement checkpoint

The four exact test literals in `baseline-replacements.json` cover the listed
13 W13 pairs. These remain historical replacement candidates and do not add to
the 571 currently assigned pairs.

| Exact test selector | Historical requirement IDs | Static scope |
| --- | --- | --- |
| `M02 recipe edit snapshots catalog cost and durable event after one submission` | MFG-002.calculation, MFG-002.restart, MFG-002.sync | Five inputs at cost 4 produce recipe cost 5 for four outputs; the recipe row is read from SQLite and after cold reopen; `sync_events` is read from SQLite. `app_store_manufacturing.dart:535-542` saves the recipe event through `_saveDirty(sync: true)`. |
| `M02 manufacturing start rejects denied and zero work before staging a durable order` | MFG-005.invalid_boundary, MFG-005.permissions, MFG-005.restart | Explicitly verifies a read-only actor has `inventoryView` and lacks `inventoryManufacturingManage`, then restores the operator grant and verifies it. Zero quantity rejects with no order/event; a valid order is read from SQLite and the application sync event is read from `store.sync.changes`; cold reopen reads the order. |
| `M02 open order edit changes recipe and locations without posting inventory` | MFG-006.invalid_boundary, MFG-006.permissions, MFG-006.physical_reads_writes, MFG-006.restart | Distinct read-only and operator effective grants are checked. Zero quantity preserves the durable order. Valid recipe, quantity, and warehouse changes are read from SQLite; no inventory postings are observed; the event payload comes from the transient application sync queue; cold reopen reads the order. |
| `M02 draft order deletion preserves one tombstone and no accounting effects` | MFG-007.permissions, MFG-007.retry_idempotency, MFG-007.restart | Distinct effective read-only/operator grants are checked. The tombstone is read from SQLite, a repeated delete preserves `deletedAt`, no accounting effects are found, the delete envelope is checked in `store.sync.changes`, and cold reopen confirms the tombstone. |

For start and draft deletion, the test's application event assertion is not a
durable outbox assertion. In the SQLite-authoritative path,
`app_store_manufacturing_order_lifecycle.dart:142-164` writes the order row,
records an in-memory sync change, and returns. Likewise,
`app_store_manufacturing.dart:645-668` writes the delete tombstone, records an
in-memory sync change, and returns. The claims do not establish durable
`sync_events` delivery for those operations.

## Source-supported open limits

- MFG-006.failure_atomicity remains open: `app_store_manufacturing_order_lifecycle.dart:62-82`
  changes the live order list and records sync before the SQLite transaction;
  that branch has no catch restoring the in-memory changes if the transaction
  fails. A database-only failure assertion would not prove this boundary.
- MFG-005.sync, MFG-006.sync, and MFG-007.sync remain open for durable outbox
  delivery. The candidate tests above inspect `store.sync.changes`, not a
  persisted `sync_events` row, for manufacturing-order actions.
- MFG-002.retry_idempotency and MFG-006.retry_idempotency remain open because
  repeated same-row updates can enqueue repeated mutations; row cardinality
  alone does not establish request identity or event replay behavior.

## Worker handoff keys

- M02-W1: `MFG-001.normal`, `MFG-001.calculation`,
  `MFG-001.physical_reads_writes`, `MFG-001.cross_module`,
  `MFG-001.failure_atomicity`; keep `MFG-001.retry_idempotency` contract-blocked.
- M02-W2: `MFG-006.failure_atomicity`, `MFG-006.sync`,
  `MFG-006.retry_idempotency`; retain the candidate's SQLite versus transient
  queue distinction above.
- M02-W3: choose the next batch from remaining `OPEN_WITHOUT_NEW_WITNESS`
  historical rows in `dispositions.json`; do not treat the 13 baseline
  replacements as new assigned pairs.

All proposed test evidence remains `NOT_RUN`.
