# R12 A01 progress

Architect branch: `audit/t01c/next/r12-a01`
Baseline: `b5c50cf11066e93183f8785e5acc64b9dfb48516`
No tests, analyzer, build, app, or Actions have been run. No central audit ledger is modified.

| Queue | State | Candidate / architect SHA | Notes |
|---|---|---|---|
| R12-A1-01 | ACCEPTED_NOT_RUN | `47fc7a8` / `f364f2f` | Account edit replay no-op; focused regression authored. |
| R12-A1-02 | ACCEPTED_NOT_RUN | `a3b1020` + `f136a99` / `1b118e8` + `f007464` | Same-code replay is a no-op; audit insertion shares the location/account transaction and injected failure witness asserts rollback. |
| R12-A1-03 | ACCEPTED_NOT_RUN | `80ab0c0` / `ef7cbd1` | Concurrent identical payment-account creation leaves one row and one transactionally inserted audit. |
| R12-A1-04 | BLOCKED_NOT_RUN | none | Sync payload/transport is A04-owned; OD-021 vs R10 policy conflict unresolved. No W1 shared-file edit. |
| R12-A1-05 | ACCEPTED_NOT_RUN | `3898dc4` / `25c643f` | Cheque settlement status and audit insert share a transaction; injected audit failure leaves pending state. |
| R12-A1-06 | BLOCKED_NOT_RUN | none | No approved same-cheque inverse boundary (OD-007); sync payload/transport belongs to A04 with unresolved OD-021/R10 conflict. |
| R12-A1-07 | ACCEPTED_NOT_RUN | `22beb5d` / `c077777` | Cheque bounce and audit are transactional; injected audit failure restores pending status and notes. |
| R12-A1-08 | BLOCKED_NOT_RUN | none | No approved same-ID inverse for bounced cheque (OD-007); sync is A04-owned with OD-021/R10 conflict. |
| R12-A1-09 | BLOCKED_NOT_RUN | none | Accounting period close has no same-ID reopen/restore operation; OD-007 policy is unresolved. |
| R12-A1-10 | BLOCKED_NOT_RUN | none | ACC-015 sync is A04-owned; no payload expansion before OD-021/R10 conflict resolution. |
| R12-A1-11 | PARTIAL_NOT_RUN | `6891720` / `9d17c70` | Default VAT-rate replay is a no-op with one audit; tax-profile selection branch is A03-W1-owned. |
| R12-A1-12 | BLOCKED_NOT_RUN | none | ACC-021 sync is A04-owned; OD-021/R10 blocks accounting payload expansion pending policy resolution. |
| R12-A1-13 | BLOCKED_NOT_RUN | none | ACC-022 sync is A04-owned; OD-021/R10 blocks accounting payload expansion pending policy resolution. |
| R12-A2-01 | BLOCKED_NOT_RUN | none integrated | No W2-owned fixed-asset reversal path or A04-owned sync snapshot path; initial acquisition-link witness did not cover either requested axis and was removed. |
| R12-A2-02 | BLOCKED_NOT_RUN | none | No W2-owned depreciation reversal/compensation path; depreciation operation/tables absent from sync snapshot mappings (A04 boundary). |
| R12-A2-03 | BLOCKED_NOT_RUN | none | Requirement classification says no app change before owner authorization; no depreciation snapshot mapping exists in W2 scope. |
| R12-A2-04 | ACCEPTED_NOT_RUN | `c9f0484` / `598fcce` | Funded drawer close deposits back to source and checks balances, session, transfer keys, and audit history. |
| R12-A2-05 | BLOCKED_NOT_RUN | none | Close has no compatible reopen/compensation path; opening a new handover session does not reverse the closed session. |
| R12-A2-06 | BLOCKED_NOT_RUN | none | Expense posting mutates app-visible expense and sync queue before save; required service file is unallocated in R12 ownership. |
| R12-A2-07 | BLOCKED_NOT_RUN | none | Retry enters the same unallocated expense-posting service and appends a sync change before save; requires owner registration. |
| R12-A2-08 | ACCEPTED_NOT_RUN | `0646ccc` + `911b321` / `e35ff1a` + `c70c990` | Expense refund reversal witness pins actual UI route and asserts cash/journal compensation, links, balance, and audit. |
| R12-A2-09 | BLOCKED_NOT_RUN | none | D05 classifies cash-flow report behavior as unresolved owner policy; no expected invalid-boundary outcome can be asserted safely. |
| R12-A2-10 | BLOCKED_NOT_RUN | none | Supplier mutation is in A02-W2-owned shared file; repeated intent appends sync events and needs that owner to implement idempotency. |
| R12-A3-01 | ACCEPTED_NOT_RUN | `09efa29` / `d5b5ce1` | Category/type values saved atomically; UI state restored on write failure. |
| R12-A3-02 | ACCEPTED_NOT_RUN | `340d299` / `4bf75f4` | Serialize category/type catalog managers with shared lifecycle guard. |
| R12-A3-03 | ACCEPTED_NOT_RUN | `fd2f4c1` / `80f56d5` | Focused category-create witness ties editor mutation to atomic save and rollback path. |
| R12-A3-04 | ACCEPTED_NOT_RUN | `4424484` / `e6db40a` | Category rename witness covers duplicate guard, type-map rename, atomic save, and restore path. |
| R12-A3-05 | ACCEPTED_NOT_RUN | `8e24fcf` / `e37d520` | Used categories archive; unused categories remove; commit failure restores saved catalog state. |
| R12-A3-06 | ACCEPTED_NOT_RUN | `2e6c3ad` / `2153c5f` | Repeated category delete exits unchanged; overlapping editors are gated. |
| R12-A3-07 | ACCEPTED_NOT_RUN | `708a924` / `d0d5f7f` | Expense type creation tied to atomic save, duplicate guard, and rollback path. |
| R12-A3-08 | ACCEPTED_NOT_RUN | `1ef1581` / `554e666` | Type rename witness covers used-expense guard, selection, duplicate guard, and rollback. |
| R12-A3-09 | ACCEPTED_NOT_RUN | `59cd508` / `befa1bf` | Type delete witness covers used/archive and unused/remove branches plus rollback. |
| R12-A3-10 | ACCEPTED_NOT_RUN | `a01cc52` / `600d201` | Type delete replay is a no-op; shared category/type editor lock is released in finally. |

All three queues are exhausted. W1: 6 accepted, 1 partial, 6 blocked. W2: 2 accepted, 8 blocked. W3: 10 accepted. Aggregate: 18 accepted, 1 partial, 14 blocked; all witnesses remain NOT_RUN.
