# M02-W2 continuation 123

**Prior head:** `6c1bc56fb34cde7ccda945549ed01f175e99cdb0`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source-only seam review and structural checks. No test, analyzer, build, application, or runtime execution. `SEC-014.normal` remains MISSING / NOT_RUN.

## SEC-014 successful resume path seam

The LoginGate button is enabled for an explicit action and its handler awaits `UnifiedSyncFactory.activeEngine(widget.store).syncNow`; the success branch requires `result.ok` and a cleared local host-suspension projection (`lib/features/security/login_gate_page.dart:221-235`; `login_gate_page_methods_01.dart:67-92`). `activeEngine` chooses a concrete Direct or LAN engine; direct adapters are cached as `DirectSyncTransportAdapter(store)` and LAN uses a concrete `LanSyncService` (`lib/core/sync_unified/unified_auto_sync_controller.dart:83-132`). Although `directEngine` exposes settings/client parameters, its cached adapter construction does not inject them; `UnifiedSyncEngine` delegates directly to the adapter (`lib/core/sync_unified/unified_sync_engine.dart:13-16,64-67`; `direct_sync_transport_adapter.dart:20-27`).

No deterministic response fixture currently drives the indexed UI through a successful resume result without a live transport. Keep MISSING until a source-level controllable seam is available; no behavior is inferred from transport implementation alone.

## Structural checks

- `git diff --check` passed.
- CSV parsed structurally with 265 data rows, 10 headers, and the existing 9/10-column row-width shape.
- Evidence manifest JSON parsed successfully.
