# M02-W2 continuation 77

**Prior head:** `72ebfbb656b8f5f39c756dd06964d976190830b9`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source review only. No test, analyzer, build, application, or runtime execution. `SEC-014.normal` remains MISSING / NOT_RUN.

## SEC-014.normal source blocker

The expected normal UI outcome is concrete: the client taps the button on the suspended LoginGate (`lib/features/security/login_gate_page.dart:221-235`), `syncNow` succeeds, the local suspension projection is false, and the page shows the resume-detected message (`lib/features/security/login_gate_page_methods_01.dart:67-92`).

The action calls `UnifiedSyncFactory.activeEngine`, which selects and constructs a concrete Direct or LAN engine from persisted identity (`lib/core/sync_unified/unified_auto_sync_controller.dart:121-132`). It does not accept an injected transport/engine or result fixture. Consequently a source-only review cannot prove the expected successful owning-path result, and a fake direct method call would miss the UI and network boundary. No candidate was added or run; the row remains MISSING.
