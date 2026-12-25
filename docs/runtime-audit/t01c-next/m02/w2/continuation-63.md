# M02-W2 continuation 63

**Prior head:** `7f964a16a0812a5fbaa4fa71820c81cefb97d152`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source review only. No test, analyzer, build, application, or runtime execution. `SEC-014.retry_idempotency` remains MISSING / NOT_RUN.

## SEC-014.retry_idempotency source blocker

The UI calls the general sync operation on each action invocation (`lib/features/security/login_gate_page_methods_01.dart:67-92`). `UnifiedSyncEngine.syncNow` accepts only an optional progress callback (`lib/core/sync_unified/unified_sync_engine.dart:64-67`); the transport interface has the same shape (`sync_transport_adapter.dart:251-259`) and exposes no request ID, replay token, or idempotency result.

Both Direct and LAN implementations route `syncNow` through the full orchestration (`direct_sync_transport_adapter.dart:511-533`, `lan_sync_transport_adapter.dart:387-409`), which pushes pending changes and pulls remote changes. A repeated status check therefore needs a defined replay contract and a controlled transport to assert cardinality and side effects. Neither is available through the inspected action seam. This is a source-mapped gap, not evidence that repeated sync actually duplicates effects; the row remains open.
