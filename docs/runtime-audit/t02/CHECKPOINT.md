# T02 — independent review wave 01

Base: `5919f1f6285698c124f2680a75e877df9f15de17` (T01 Batch 43), unchanged. T01 recorded 3425/3426 applicable static accepted, 1 PARTIAL, 2 owner-approved N/A. T02 is separate; all execution remains NOT_RUN. No Main merge.

## Actual delivery

- Checked 36 distinct witness paths for 64 high-risk ledger rows at the exact base (Direct recovery, SQL editor, Windows installer, phase-4 cutover, foundation/cost/accounting). 15 paths returned 404 (20 sampled rows); 21 were present (42 sampled selector strings found, 2 absent). This is a locator audit, not semantic certification.
- Recovered 15 historical files from their recorded witness commits; these cover 24 ledger rows including four collateral cases. The installer download witness uses the stronger historical AUX-002 version (exact bytes and rediscovery) with a combined selector containing both prior names. All 17 distinct application import paths and the shared M03 fixture exist at the base. Original T01 anchors are preserved as historical provenance; no blanket acceptance or count inflation.
- Run no tests, Analyzer, Build, app or Actions. Imported files still need API/fixture compatibility, expected-value and semantic review before execution.
- Register contains all 3428 unique ledger keys, with the two owner-approved N/A preserved.

## Locator totals after restoration

- PENDING_LOCATOR: 3358
- PRESENT_PENDING_SEMANTIC: 42
- RESTORED_PENDING_SEMANTIC: 24
- OWNER_NA: 2
- SELECTOR_MISMATCH: 2

## High-priority independent findings (not closed)

1. T02-F01: Historical evidence was distributed across worker commits; a high T01 static ratio did not guarantee that its tests were present on the central candidate. The 15 restored files are a first integration batch only. Continue reconciling every applicable witness path and selector with the historical exact revision. Do not delete evidence or copy worker production code indiscriminately. Validate imported tests against the current APIs, fixture isolation and intended behavior, then re-anchor with exact new selectors.
2. T02-F02: AUX-063.calculation and AUX-073.restart have existing central files whose recorded selector strings were not found. Inspect exact historical revision, compare the methods and expected values, then reconcile without overwriting newer central tests.
3. T02-F03: SYS-036.normal / failure_atomicity / retry_idempotency. The mounted editor calls the SQL transaction and only after it returns calls the audit logger in a separate await. A crash or audit failure between the durable write and audit record can leave an already-committed edit without its normal audit event; receipt replay deliberately skips the audit. Review atomic audit integration or a durable outbox and author fault/reopen/retry witnesses. Existing intent test covers data and preimages, not the mounted audit event across that failure window. No production fix claimed yet.
4. T02-F04: SYS-005.sync: source enforces matching scoped job, sequence and cursor for snapshot ACK; the witness uses real independent SQLite stores and controlled wire, not a two-device production run. Review legacy peer compatibility and general ACK path separately before certification. No bypass or regression asserted without full adapter review.
5. T02-F05: AUX-063/073/074.reversal: recovery uses hashed online backup and restores to a distinct file. It does not establish historic data absent before capture. Review raw archives' Windows ACLs, retention/storage exhaustion, and external writer exclusion; the process lock is advisory. Authored witnesses check a subset of mutations and archived rows; also validate current-state expected values and noninterference.
6. AUX-034.reversal remains PARTIAL and blocked on the actual authorized isolated installed-version Windows rollback with trusted publisher/manifest and safe data handling. A prepared kit is not execution.

## Next

First reconcile remaining locator rows in batches, with an explicit record for historical-only evidence and updated selectors. Review source/test/expected values independently; maintain a defect queue and repair candidate sources only after confirming each defect. T03 only with explicit permission on isolated Windows; retain NOT_RUN. No change to T01 register or main.
