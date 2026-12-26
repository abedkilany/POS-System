# M01 closure-first checkpoint — 2026-12-26, batch 2

## New proposals for immediate central review

- `SAL-016.restart` → proposed `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`; manager proposal `92574bfb438eb08beaf3329e04b4641cad832152`.
- `CSH-012.failure_atomicity` → proposed `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`; manager proposal `b2e4c6edab3a25e3286767ace91b553eb87d764f`. The manager proposal corrects the owner-route locator to `account_ledger_widgets.dart`.
- `AUX-074.invalid_boundary` → proposed `ACCEPTED_NOT_RUN / SCOPED_DIRECT_WITNESS`; manager proposal `d12ef6cad5a83076a45547dd166a4fe2b6b398bb`.

These reuse exact existing witnesses. Full source/test revision, selectors, ranges, fixture, expected values and SHA-256 are in the per-key proposal files. All remain NOT_RUN and pending independent central review; none is counted as centrally accepted.

## Central baseline and proposal status

The pinned ledger at `78c54d9de4556c1e0d3ec93216329c5f79d5f00e` remains unchanged: M01 has 899 tracked keys, 791 accepted, and 108 open (42 PARTIAL, 51 MISSING, 15 BLOCKED). The three proposals above would add three acceptances and reduce the open count only if the central architect accepts them.

Published worker proposals remain separate from central acceptance:

- W1 `061ce6b` deep-triaged all 17 provisional unresolved keys; a follow-up `aeac055875250685385fd03b9e279c19230dc5b3` verified its six existing defect hypotheses. No W1 acceptance proposal is claimed.
- W2 `fc1a405bb289ccdc7f1cccb07274ed682f4440a6` covers the exact 30-key assignment. It records the AUX-074 boundary candidate, other TEST_ONLY/ENVIRONMENT/defect proposals, the five existing defect checks, and preserves already accepted `ACC-019.reversal` after correcting an out-of-scope review. No central ledger changes.
- W3 latest verified batches include `d818ad2d966ab222e9d752cfe966ae1a269bface` correcting the CSH-012 route locator and proposing its existing witness; other source-backed defect and test-only proposals remain open. Further W3 review is active.

## Limits and active work

All evidence work remains static and NOT_RUN. No production/test source is changed by the manager, and no test, analyzer, build, app, or Actions execution occurred. The manager continues closure-first review; W2 and W3 remain active. W1 lane review has completed. The requested `gpt-6-luna/high` was selected and listed as available; actual per-worker runtime receipts remain unverified. T01c stays open and no phase closure is proposed.
