# M02-W2 continuation 85

**Prior head:** `b75b09eeadeb914c24972fbf456cf23d4cc60143`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source review and structural checks only. No test, analyzer, build, application, or runtime execution. `SEC-014.normal` remains MISSING / NOT_RUN.

## SEC-014.normal technical seam review

The indexed UI handler at `lib/features/security/login_gate_page_methods_01.dart:67-92` calls `UnifiedSyncFactory.activeEngine(widget.store).syncNow()` and shows the resume-detected outcome only when the result is successful and the runtime suspension flag is cleared. The factory (`lib/core/sync_unified/unified_auto_sync_controller.dart:83-132`) selects and caches concrete adapters: Direct uses `DirectSyncTransportAdapter(store)` and LAN constructs `LanSyncTransportAdapter` over a concrete `LanSyncService`. Although `directEngine` has `settings` and `client` parameters, it creates the cached adapter without passing an injectable response/transport; the Direct adapter itself constructs concrete signaling and pairing services (`lib/core/sync_unified/direct_sync_transport_adapter.dart:20-30`). `UnifiedSyncEngine` simply forwards `syncNow` to its adapter (`lib/core/sync_unified/unified_sync_engine.dart:13-16,64-67`).

Therefore the success branch and local clear cannot be driven deterministically through this UI route with the current seam. A source-only branch reading or manually clearing suspension keys would not establish the indexed normal operation. No candidate was authored; the row remains MISSING until a transport response fixture/injection path exists.
