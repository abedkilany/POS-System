# R12 A01 progress

Architect branch: `audit/t01c/next/r12-a01`
Baseline: `b5c50cf11066e93183f8785e5acc64b9dfb48516`
No tests, analyzer, build, app, or Actions have been run. No central audit ledger is modified.

| Queue | State | Candidate / architect SHA | Notes |
|---|---|---|---|
| R12-A1-01 | ACCEPTED_NOT_RUN | `47fc7a8` / `f364f2f` | Account edit replay no-op; focused regression authored. |
| R12-A1-02 | ACCEPTED_NOT_RUN | `a3b1020` + `f136a99` / `1b118e8` + `f007464` | Same-code replay is a no-op; audit insertion shares the location/account transaction and injected failure witness asserts rollback. |
| R12-A2-01 | BLOCKED_NOT_RUN | none integrated | No W2-owned fixed-asset reversal path or A04-owned sync snapshot path; initial acquisition-link witness did not cover either requested axis and was removed. |
| R12-A2-02 | BLOCKED_NOT_RUN | none | No W2-owned depreciation reversal/compensation path; depreciation operation/tables absent from sync snapshot mappings (A04 boundary). |
| R12-A2-03 | BLOCKED_NOT_RUN | none | Requirement classification says no app change before owner authorization; no depreciation snapshot mapping exists in W2 scope. |
| R12-A3-01 | ACCEPTED_NOT_RUN | `09efa29` / `d5b5ce1` | Category/type values saved atomically; UI state restored on write failure. |
| R12-A3-02 | ACCEPTED_NOT_RUN | `340d299` / `4bf75f4` | Serialize category/type catalog managers with shared lifecycle guard. |
| R12-A3-03 | ACCEPTED_NOT_RUN | `fd2f4c1` / `80f56d5` | Focused category-create witness ties editor mutation to atomic save and rollback path. |
| R12-A3-04 | ACCEPTED_NOT_RUN | `4424484` / `e6db40a` | Category rename witness covers duplicate guard, type-map rename, atomic save, and restore path. |

Current dispatch: W1 `R12-A1-03`; W2 `R12-A2-04`; W3 `R12-A3-05`.
