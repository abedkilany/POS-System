# M02-W2 continuation 61

**Prior head:** `7f2bcd7c0c5133fb04562f01bcdb2785ce40ea58`

**Agent configuration:** requested `gpt-6-luna` / `high`; no independent runtime configuration readback is exposed in this session.

**Execution:** source review only. No test, analyzer, build, application, or runtime execution. `SEC-014.physical_reads_writes` remains MISSING / NOT_RUN.

## SEC-014.physical_reads_writes source map

The resume-status handler at `lib/features/security/login_gate_page_methods_01.dart:67-92` invokes `UnifiedSyncFactory.activeEngine(widget.store).syncNow()` and then checks `runtime.isSuspendedByHost`. The runtime projection (`lib/data/app_store_domains_runtime.dart:55-60`) reads suspension state and reason through `ClientSuspensionStateStore`.

That store (`lib/core/sync_unified/sync_device_state.dart:732-761`) uses three independent local scalar keys: `client_suspended_by_host_v1`, `client_suspended_by_host_reason_v1`, and `client_suspended_by_host_updated_at_v1`. `markSuspended` and `clear` write these keys sequentially. A full physical witness for this action needs a controlled sync response plus direct reads of the relevant persisted keys before/after. The active-engine factory (`lib/core/sync_unified/unified_auto_sync_controller.dart:121-132`) constructs concrete transports without an injectable test engine, so this path currently lacks that deterministic boundary. No persisted postimage is claimed.
