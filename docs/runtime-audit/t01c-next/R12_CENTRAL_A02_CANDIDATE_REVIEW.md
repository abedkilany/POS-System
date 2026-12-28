# R12 central integration R1 — A02 candidate batch

Parent 8b29009128e2b1163338ab2c522af08c15c20ac7; A02 pinned 29186cb03942705aae4a37cc66b3b5fe387dba98. All 14 A02 focused candidate tests/historical selectors reviewed for actual assertion scope, and changed routes/production files reviewed for the targeted defects. Details: [R12_CENTRAL_A02_CANDIDATE_REVIEW.csv](R12_CENTRAL_A02_CANDIDATE_REVIEW.csv).

## Actual central source fix

DLV-003: initial source `deleteDeliveryNote` writes another tombstone version and sync event even when already deleted, and makes memory visible before persistence. A02 candidate witness present but source was not changed. Implemented authoritative conditional payload preparation in existing `_persistBusinessAndSync` helper (existing callers unchanged). Under the transaction, read only target note and its items; existing tombstone produces no event/sequence/write, otherwise update tombstone metadata without rewriting line items, persist outbox and publish cache after commit. Non-SQLite path has existing tombstone early return (not claimed atomic). Strengthened witness for late sync_event failure, full durable preimage, overlapping deletion, one event, unchanged items and retry after same-process reload; fixed queue join (event_id, not pending row id). Controlled local scope; no remote receiver or process restart claim.

## Main follow-up findings

BAR-003 is compensation through new product updates not one transaction; PRD-007 cache equality before durable save may suppress needed retry after failed first write; PRD-001 and PRD-012 use outer transaction but legacy writes may publish before outer commit; SAL-004 empty restart is vacuous without first verifying D04 durable nonempty draft. PUR-005 service-level cardinality is narrower than all exact route effects; QUO-005 per-build token is not stable across rebuilds. Do not promote these or merge A02 as a whole. PUR-012 separate correction (request fingerprint and replay refresh) is still open.

## Cumulative checkpoint

5 A01 + 12 A03 shared-service axes + 1 DLV-003 central repair integrated candidates = 18 axes. 38/77 previously focused candidates reviewed at scoped depth (24 A03, 14 A02), 25 reviewed need follow-up, 39 still need individual review (A04/A05/A06). All 362 remain open officially. No Tests, Analyzer, Build, app, Actions, PR, main merge. No canonical ledger change. Resume on current branch; next A04/A05/A06 candidate review and targeted shared repair, then resolve remaining scoped review notes.
