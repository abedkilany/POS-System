# SEC-014.restart candidate

Added a NOT_RUN durable projection candidate using `AppStore.runtime.markSuspendedByHost` and `clearSuspendedByHost`. It persists a client identity and suspension reason/updatedAt, queries the setting and compatibility mirror, closes the SQLite-backed store, initializes a fresh AppStore, checks the suspended projection, clears it through the runtime port, and reopens a second time to check the cleared projection and client identity.

This covers persisted identity and local suspension state across fresh AppStore instances. It does not drive `LoginGatePage._checkSuspensionStatus` or a controlled `syncNow` host response. `UnifiedSyncFactory.activeEngine` chooses concrete LAN/Direct adapters without an injected test transport at that call site, so the candidate cannot claim the remote resume-status operation or response handling. Keep MISSING / NOT_RUN pending an injectable/controlled transport boundary or accepted owner contract. No tests or runtime actions were run.

Refs: `lib/features/security/login_gate_page_methods_01.dart:67-92`; `lib/core/sync_unified/sync_device_state.dart:732-761`; `lib/core/sync_unified/unified_auto_sync_controller.dart:83-132`; `lib/data/app_store_access_auth.dart:149-165`; test `test/runtime_audit_t01c_m02_w3_suspension_restart_test.dart`.

## SEC-014.physical_reads_writes companion selector

The same test now directly checks `settings` and `local_key_values` for all three suspension keys and the app identity before/after fresh-store reopen and after the local clear operation. This is a narrow durable local storage trace. It still does not observe the network read/write performed by `syncNow`; preserve MISSING / NOT_RUN for the indexed resume-check I/O boundary.
