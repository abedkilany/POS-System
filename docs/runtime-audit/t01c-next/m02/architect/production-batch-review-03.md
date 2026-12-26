# M02 architect static review — suspension persistence

Static review only; no tests or runtime commands were run. All cases remain `NOT_RUN`.

W3's `SEC-014.restart` and `SEC-014.physical_reads_writes` witness at `test/runtime_audit_t01c_m02_w3_suspension_restart_test.dart` directly calls the AppStore suspension mark/clear methods. It reads `settings` and `local_key_values` for the client identity and suspension flag/reason/timestamp, closes and reopens validated SQLite into fresh AppStore instances, and checks that suspension and the cleared state survive those restarts. The local durable projection is source-aligned and useful partial evidence.

The witness does not tap LoginGate's “Check resume status” action or drive `UnifiedSyncFactory.activeEngine(...).syncNow()` through a controlled transport. It therefore does not establish the indexed route's receiving peer, transport result, or user feedback. Keep both axes `PARTIAL` / `NOT_RUN`; do not claim route-level restart or physical transport coverage.

Refs: `lib/data/app_store_access_auth.dart:149-169`; `lib/data/app_store_domains_runtime.dart:55-110`; `lib/features/security/login_gate_page_methods_01.dart:67-92`; `lib/core/sync_unified/sync_device_state.dart:732-761`.
