# M02 manager checkpoint 01

Scope is the three unlaned manager-owned keys from Issue #17. This checkpoint is a manager proposal only; it does not alter the central ledger or its acceptance state.

| Requirement | Previous | Proposed | Evidence artifact |
|---|---|---|---|
| `MFG-002.retry_idempotency` | PARTIAL / TEST_ONLY | PARTIAL / TEST_ONLY | `MFG-002-retry-idempotency-review-01.md` |
| `MFG-006.retry_idempotency` | PARTIAL / TEST_ONLY | PARTIAL / TEST_ONLY | `MFG-006-retry-idempotency-review-01.md` |
| `MFG-006.failure_atomicity` | BLOCKED / IMPLEMENTATION_DEFECT | BLOCKED / IMPLEMENTATION_DEFECT | `MFG-006-failure-atomicity-review-01.md` |

Current manager-owned disposition counts: 0 accepted proposals; 2 PARTIAL; 1 BLOCKED; categories TEST_ONLY 2, IMPLEMENTATION_DEFECT 1. Execution remains NOT_RUN. Added isolated MFG-002 and MFG-006 replay candidates. MFG-002 asserts one durable event and final BOM state; MFG-006 distinguishes the durable order row from the in-memory queued command because the SQLite route does not flush that queue. Both remain unrun and unaccepted; source appears to record each replay separately against the central single-event/single-command oracle. The failure candidate observes a cache/outbox-before-write mismatch but cannot establish the expected recovery contract. MFG-006 failure atomicity remains blocked pending production support or an owner-approved contract. The manager lane remains open pending W1/W2/W3 review and consolidation.

