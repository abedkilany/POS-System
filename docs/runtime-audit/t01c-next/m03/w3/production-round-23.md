# M03-W3 T01c Production Round 23 — automatic sync concurrency

## Scope and disposition

Reviewed `AUX-011.concurrency` from the pinned central ownership ledger. Prior/current was `MISSING / UNRESOLVED`; the worker-authored candidate proposes `PARTIAL / TEST_ONLY`, pending independent review. See `triage-AUX-011-concurrency.md` for source and scope.

## Candidate witness

Added `test/runtime_audit_t01c_m03_w3_auto_sync_concurrency_test.dart` at source revision `1726432c5292b53c12c4e75e2759b273fcf3401e`, selector `M03 repeated automatic LAN start does not overlap a pending client push`, test full-file SHA-256 `bcdc870141f54915feba2c13cdae5e17856be9d1ace3a2dcaf6f68c0a75b1003`. It uses `test/runtime_audit_t01c_m03_fixture.dart` (SHA-256 `108a753cc46ef70f6e0078fa43c1b0e84ab5a7c58650f0360348d0f4783c397a`) to create a temporary file-backed Client store and loopback Host. The first push is held at a completer; a second controller `start()` occurs while the first is active; the candidate expects one push request, an ACK, and an independent SQLite queue query with exactly one `synced` row for each seeded change ID. The first payload's ID set is compared with the pre-request `pendingChangesForTarget('host')` set.

This is source-authored evidence only. It was not compiled or executed; all outcomes are candidate assertions, not observed runtime results. The route starts the real `UnifiedAutoLanSyncController`; the full `VentioApp` startup delay/wrapper is not mounted, and Direct auto-sync is not covered.

## Scope counts

Pinned central M03-W3 scope remains 52 open = 41 PARTIAL, 7 MISSING, 4 BLOCKED. Combining current proposals through Round 23 gives 42 PARTIAL, 4 MISSING, 6 BLOCKED; categories 19 UNRESOLVED, 16 TEST_ONLY, 8 IMPLEMENTATION_DEFECT, 7 ENVIRONMENT, 2 FUNCTIONAL_DECISION. Central independent review is required before any status or category change.

No test, analyzer, build, app, browser, Actions, external service, or production data was run or contacted. Execution remains `NOT_RUN`.
