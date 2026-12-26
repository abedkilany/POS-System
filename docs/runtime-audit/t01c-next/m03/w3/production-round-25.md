# M03-W3 T01c Production Round 25 — app startup sync concurrency

## Scope and disposition

Revisited `AUX-011.concurrency` from the pinned central ledger after the Round 23 candidate left the `VentioApp` startup wrapper unmounted. Prior/current remains `MISSING / UNRESOLVED`; the combined worker-authored proposal remains `PARTIAL / TEST_ONLY`, pending independent static review and runtime evidence. The central ownership ledger is unchanged. See `triage-AUX-011-concurrency.md` for the combined per-key record.

## Additional candidate witness

Added `test/runtime_audit_t01c_m03_w3_app_startup_sync_concurrency_test.dart`, source revision recorded by this commit, lines 14-149, selector `M03 VentioApp post-login startup sends one pending LAN change`, full-file SHA-256 `c1f71e3535bfb5b5975a1c6e7defa0235e286dbdc136c103ae46cb8d90b00237`. It uses the file-backed Client fixture and the fixture's shared test database; logs in with remember enabled, seeds a pending device-name change, configures a local loopback LAN endpoint, then pumps `VentioApp`. Candidate assertions wait for the app-startup controller's push and pull, compare pushed IDs with the seeded pending IDs, query SQLite queue JSON independently and require exactly one synced row per expected ID, and require exactly one push request.

The source path it targets is `lib/app_split_01.dart:96-143` (active-user initialization, 500 ms `_startSyncAfterLogin` delay, and app-owned auto-controller start) plus the post-frame startup path at `lib/app_split_01.dart:339-341`. Fixture setup at `test/runtime_audit_t01c_m03_fixture.dart:64-94` registers its file-backed database before the app-owned store initializes. The prior Round 23 witness explicitly overlaps a second controller `start()` during a held first push and checks durable ACK settlement. Together these witnesses address both the parent startup route and the overlapping controller operation with candidate assertions.

Evidence is static/authored only. Neither candidate was compiled or executed; no runtime outcomes are claimed. Execution remains `NOT_RUN`. Direct auto-sync remains outside this candidate's route, and independent review is required before any central ledger change.

## Scope counts

The pinned central M03-W3 scope remains 52 open. Combining proposals through Round 25 remains 42 `PARTIAL`, 4 `MISSING`, and 6 `BLOCKED`; categories remain 18 `UNRESOLVED`, 17 `TEST_ONLY`, 8 `IMPLEMENTATION_DEFECT`, 7 `ENVIRONMENT`, and 2 `FUNCTIONAL_DECISION`. The added witness does not change the proposal count or category.

No test, analyzer, build, app, browser, Actions, external service, or production data was run or contacted.
