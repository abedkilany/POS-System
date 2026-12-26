# M03-W3 T01c Production Round 26 — Direct startup feasibility

## Scope and disposition

Checked whether the indexed `AUX-011.concurrency` parent startup obligation also requires the parallel Direct controller. It does call both automatic controllers (`lib/app_split_01.dart:135-136`), so the LAN-only Round 23/25 witnesses do not establish the whole startup route. Proposed status remains `PARTIAL / TEST_ONLY` only for the independently supported LAN startup push and controller overlap assertions. The Direct branch remains an explicit limitation; no acceptance or execution is claimed.

## Direct evidence and feasibility

`test/runtime_audit_startup_background_test.dart:102-122` is an existing source-text test for Direct controller guards and no-fallback logic; it does not behaviorally exercise the `VentioApp` startup or a Direct push. The static feasibility check found no injectable peer/transport seam for a bounded controlled Direct loopback candidate without production changes: `UnifiedSyncFactory.directEngine` caches `DirectSyncTransportAdapter` and does not forward its declared `settings`/`client` arguments (`lib/core/sync_unified/unified_auto_sync_controller.dart:95-120`); the adapter constructs `DirectPeerSignalingService` and `DirectPeerPairingService` internally (`lib/core/sync_unified/direct_sync_transport_adapter.dart:20-28`); its Client path fetches ICE and opens `DirectPeerConnectionService.connectAsClient` (`direct_sync_transport_adapter.dart:139-165`), then uses the peer data channel for sync requests. A local HTTP loopback receiver would control signaling only and cannot stand in for that data channel. No focused test was added because it could not assert the indexed Direct operation under the no-production-change scope.

The LAN witness and Direct feasibility details are in `triage-AUX-011-concurrency.md`. Execution remains `NOT_RUN`.

## Scope counts

Pinned central M03-W3 scope remains 52 open. Current worker proposals remain 42 `PARTIAL`, 4 `MISSING`, 6 `BLOCKED`; categories remain 18 `UNRESOLVED`, 17 `TEST_ONLY`, 8 `IMPLEMENTATION_DEFECT`, 7 `ENVIRONMENT`, 2 `FUNCTIONAL_DECISION`. This source-only feasibility finding does not create or accept an additional candidate.

No test, analyzer, build, app, browser, Actions, external service, or production data was run or contacted.
