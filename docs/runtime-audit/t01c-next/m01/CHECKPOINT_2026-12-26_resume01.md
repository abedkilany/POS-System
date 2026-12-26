# M01 resume checkpoint — 2026-12-26, batch 1

Status: OPEN / static review in progress. Execution: NOT_RUN. No production source, tests, central ledger, or archived ref was changed.

## Verified baseline and refs

- Central reconciliation: `78c54d9de4556c1e0d3ec93216329c5f79d5f00e`.
- Manager branch before this batch: `f70b49f1e52d7165e42d352fc64e47aff15f1285`.
- Live lane heads still match their pinned refs: W1 `76b140be54ff10d31305a467ae4d9032130254ee`, W2 `7d873f3bfcf1753af6224636f2b04dfd9832a28d`, W3 `8dc9984ab5fe4d562786aea3624ed6d189105421`.
- The Cloud checkout started clean on `main` at `02b8cef554d2caf26b485b6813e366963d97ee49`; work is kept in a separate manager worktree.

## Completed in this batch

- Recorded the manager-owned `ACC-020.failure_atomicity` static review in `DECISION_ACC-020_failure_atomicity_2026-12-26.json`. Status/category stay BLOCKED / IMPLEMENTATION_DEFECT. Source order shows `accounting_periods` insert → notification → separate audit insert. The existing test at `dc015c...:test/runtime_audit_w03_accounting_behavior_test.dart:985-1003` injects only failure of the initial period insert and does not cover audit-write rollback. No acceptance is added.
- Compared the two archived candidate deltas against their accepted witness versions. The sale calculation candidate is a different, stronger unexecuted posted-sale case, but `SAL-015.calculation` is already accepted and it does not address a remaining open key; it is not counted. The AUX-074 candidate removes many persisted foundation and Arabic-label assertions present in the accepted witness; keep the accepted witness and do not replace it.

## Current M01 tracking scope

The canonical scope remains 899 keys: 791 accepted, 42 PARTIAL, 51 MISSING, 15 BLOCKED; 108 open. This batch proposes zero new acceptances and leaves all aggregate counts unchanged. Lane reviews are active; their evidence reports are pending. No keys are moved between lanes.

## Worker/runtime state

Three requested lane workers were started with `gpt-6-luna/high` selected because that model/effort is listed as available. Active model receipts and actual worker runtime settings are unverified. W1 and W2 have returned initial evidence; deeper reviews continue. W3 review is pending. Do not report all workers stopped.
