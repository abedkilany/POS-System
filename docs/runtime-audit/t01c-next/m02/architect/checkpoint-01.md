# M02 manager checkpoint 01

Scope is the three unlaned manager-owned keys from Issue #17. This checkpoint is a manager proposal only; it does not alter the central ledger or its acceptance state.

| Requirement | Previous | Proposed | Evidence artifact |
|---|---|---|---|
| `MFG-002.retry_idempotency` | PARTIAL / TEST_ONLY | PARTIAL / IMPLEMENTATION_DEFECT (proposed) | `MFG-retry-identity-defect-review-02.md` |
| `MFG-006.retry_idempotency` | PARTIAL / TEST_ONLY | PARTIAL / IMPLEMENTATION_DEFECT (proposed) | `MFG-retry-identity-defect-review-02.md` |
| `MFG-006.failure_atomicity` | BLOCKED / IMPLEMENTATION_DEFECT | BLOCKED / IMPLEMENTATION_DEFECT | `MFG-006-failure-atomicity-review-01.md` |

Current central manager-owned status counts remain 0 accepted proposals; 2 PARTIAL; 1 BLOCKED. Proposed manager categories are IMPLEMENTATION_DEFECT 3 (two replay-identity hypotheses and MFG-006 failure atomicity). Execution remains NOT_RUN. `MFG-retry-identity-defect-review-02.md` records the shared lack of request identity and the source contradiction to the central one-event/one-command oracle, with candidate hashes and minimal future repair. MFG-006 failure atomicity remains blocked pending production support or an owner-approved recovery contract. No production change is proposed in this phase.

