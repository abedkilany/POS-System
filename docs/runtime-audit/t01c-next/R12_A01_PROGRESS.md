# R12 A01 progress

Architect branch: `audit/t01c/next/r12-a01`
Baseline: `b5c50cf11066e93183f8785e5acc64b9dfb48516`
No tests, analyzer, build, app, or Actions have been run. No central audit ledger is modified.

| Queue | State | Candidate / architect SHA | Notes |
|---|---|---|---|
| R12-A1-01 | ACCEPTED_NOT_RUN | `47fc7a8` / `f364f2f` | Account edit replay no-op; focused regression authored. |
| R12-A2-01 | BLOCKED_NOT_RUN | worker candidate `a9ac08a` not integrated | W2 could not find reversal or snapshot sync path in its ownership; original acquisition-link witness did not cover either requested axis and was rejected. |
| R12-A3-01 | ACCEPTED_NOT_RUN | `09efa29` / `d5b5ce1` | Category/type values saved atomically; UI state restored on write failure. |
| R12-A3-02 | ACCEPTED_NOT_RUN | `340d299` / `4bf75f4` | Serialize category/type catalog managers with shared lifecycle guard. |

Current dispatch: W1 `R12-A1-02`; W2 `R12-A2-02`; W3 `R12-A3-03`.
