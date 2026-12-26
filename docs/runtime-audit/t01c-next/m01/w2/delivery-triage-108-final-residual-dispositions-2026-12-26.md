# M01-W2 final-pass residual dispositions — 2026-12-26

Final pass over the amended exact 30-key assignment, using only already collected evidence. No tests/analyzers/builds/runtime/Actions were run; execution remains `NOT_RUN`. No ledger or accepted-case list was edited. `AUX-074.invalid_boundary` is already with the manager for central review from triage #103 and is not re-proposed here. Out-of-scope `ACC-019.reversal` remains excluded per correction #107.

The other 29 assigned keys have no additional independently supportable closure candidate in the existing evidence:

| Residual category | Keys | Remaining blocker |
|---|---|---|
| `IMPLEMENTATION_DEFECT` | `SAL-003.permissions`, `SAL-016.permissions`, `ACC-002.failure_atomicity`, `ACC-004.failure_atomicity`, `ACC-021.failure_atomicity`, `ACC-021.sync`, `RPT-009.reversal` | Exact gaps/defect traces are in #95, #97, #106. Remediation or the specified sync delivery evidence is required; no production change was made. |
| `FUNCTIONAL_DECISION` | `ACC-020.invalid_boundary` | Owner must decide reversed-period date behavior; exact source and question are in the prior W2 ACC-020 finding. |
| `ENVIRONMENT` | `CUS-007.calculation`, `SAL-013.calculation`, `PUR-014.calculation`, `CSH-011.calculation`, `AUX-030.retry_idempotency`, `AUX-030.concurrency`, `AUX-030.failure_atomicity`, `AUX-030.restart` | Four PDF outputs lack a pinned cross-platform semantic text/value observer; AUX-030 lacks a deterministic Direct transport/trace producer seam. See #98 and #99. |
| `TEST_ONLY` | `SAL-016.restart`, `EXP-009.reversal`, `PUR-014.retry_idempotency`, `ACC-008.retry_idempotency`, `ACC-016.retry_idempotency`, `AUX-074.reversal` | Existing witnesses are partial for the exact owner route or required side-effect/recovery invariant; see #96, #101, #104, #105. |
| `UNRESOLVED` | `CUS-007.retry_idempotency`, `CUS-007.concurrency`, `QUO-005.retry_idempotency`, `PUR-004.retry_idempotency`, `ACC-002.retry_idempotency`, `ACC-014.reversal`, `ACC-019.sync` | No exact replay contract, full print-dispatch observer, supported inverse policy, or complete same-company sync delivery witness is established. Evidence limits are recorded in #97 and #101. |

No residual item is represented as accepted. The list reflects worker review proposals only; the central architect retains independent acceptance authority.
