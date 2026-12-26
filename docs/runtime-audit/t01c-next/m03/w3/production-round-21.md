# M03-W3 T01c Production Round 21 — AUX-041 reversal policy

## Scope and disposition

Reviewed `AUX-041.reversal` only against the pinned central M03 ledger. Current is `MISSING / UNRESOLVED`; proposed is `BLOCKED / FUNCTIONAL_DECISION`. See `triage-AUX-041-reversal.md` for exact sources, options, and recommendation.

## Finding

The indexed operation is the Diagnostics page's clear-technical-logs action. It invokes `AppLogger.deleteAll(includeImportant: true)`, which deletes durable `app_logs` rows after flushing pending entries. The earlier W3 Round 01 reversal note described `SyncDiagnosticsLog.clearSyncTrace`, a different function, and cannot support this key. Existing service-level concurrency/failure tests do not assert a reversal outcome. Owner Decision 05 requires an appropriate recovery policy for sensitive deletion but does not specify whether log payloads must be restorable or only the deletion event attributable. Owner decision is needed before selecting the test oracle.

## Scope counts

At the pinned central snapshot M03-W3 remains 52 open: 41 PARTIAL, 7 MISSING, 4 BLOCKED. Combining proposals in Rounds 18–21 leaves 41 PARTIAL, 5 MISSING, 6 BLOCKED, and categories 25 UNRESOLVED, 12 TEST_ONLY, 8 IMPLEMENTATION_DEFECT, 5 ENVIRONMENT, 2 FUNCTIONAL_DECISION. Central ledger is unchanged; independent review is required.

No tests, analyzer, build, app, browser, Actions, external service, or production data were run or contacted. Execution remains `NOT_RUN`.
