# R12 central integration R1 — A03 profile batch

Parent ceca125a5344ceab5f365c75d8399073c19b7eb6; A03 delivery c2e01c3888f2f828372bbf16823e49206971a3d2. The 24 initial A03 focused candidates were reviewed at their pinned tests/source and historical W14/W15 selectors. See [R12_CENTRAL_A03_CANDIDATE_REVIEW.csv](R12_CENTRAL_A03_CANDIDATE_REVIEW.csv).

## Actual source repair

Shared native SQLite profile save (12 failure-atomicity candidate axes SET-002/003/004/005/006/007/008/012/014/015/020/022): integrate A03 transaction with existing _persistBusinessAndSync, preserve _wants('storeProfile') gating, and repair a newly identified stale scalar cache bug. A03's direct BusinessSqliteStore.saveKeyJson uses SQLite but bypasses LocalDatabaseService's scalar mirror. A subsequent reload could use stale data. Publish only the committed store_profile_v5 scalar after transaction succeeds; do not clear or flush unrelated pending state via refreshSqliteMirrorAfterRollback. Test strengthened to check injected trigger message, physical sync_events/pending_sync_changes/sync_queue snapshots, visible + scalar mirror preimage, successful retry and local reload. The fixture is local-only, not live peer sync or actual process restart; exact UI field routes and non-SQLite behavior are not promoted.

## Other findings: 12 axes remain for corrective follow-up

- Six historical concurrency/cross-module axes have narrower assertions than assigned fields. W14 tests inspect returned sale snapshot or outcome after same-process reload; not proof of immediate full winning snapshot/outbox or durable sale readback. W15 cash policy test does not compare winning event and active policy concurrently.
- Six security/identity axes: SEC-001 nested transaction notification / separate session publish; SEC-003 local marker test only and stale auth-cache clear vulnerability; SEC-006/009 early deletion trigger misses late audit (AuditLogger outside transaction); SET-001 compensating writes after rollback and secure identity risks; SET-009 rollback mirror clearing unrelated pending writes. Preserve candidates on architect head; do not import whole source files.
- New profile source and test are integrated candidates, NOT_RUN; no central acceptance. 5 A01 axes plus shared source/evidence covering 12 A03 axes integrated in this branch. 12 other A03 candidate axes reviewed and still need correction or more exact evidence; the other 53 of 77 focused candidates are not yet individually reviewed in R1. 362 remain officially open.
- Next: strengthen dedicated concurrent profile full-winner witness; address security/identity atomicity boundaries with scoped interfaces (no broad mirror resets); review remaining A02/A04/A05/A06 candidates. No tests/analyzer/build/app/Actions/PR/main merge.
