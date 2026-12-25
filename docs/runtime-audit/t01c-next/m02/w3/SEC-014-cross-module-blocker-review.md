# SEC-014.cross_module technical blocker

Reviewed whether the existing local peer fixture can exercise the suspended-client resume action. No tests or runtime actions were run; execution remains `NOT_RUN`.

`LoginGatePage._checkSuspensionStatus` invokes `UnifiedSyncFactory.activeEngine(widget.store).syncNow()`. The factory selects and caches concrete LAN/Direct adapters from identity; this action has no injectable adapter/service parameter. Existing deterministic peer coverage in `test/runtime_audit_sync_peer_roundtrip_test.dart` instantiates `LanSyncTransportAdapter` directly and its `_InMemoryHostPeer` simulates ordinary push/pull, not the Host device-access suspension state or the LoginGate action.

The receiver boundaries differ by transport. Direct control-plane response handling reads `/api/sync/device-access` and may mark/clear local suspension. LAN Host access checks read `SyncDeviceAccessStore`; client pull/ACK and local clear are another path. The client-local suspension flag does not prove what the Host received or acknowledged. Without a transport-specific peer that implements these access responses and can be selected by the actual LoginGate action, a local projection test would not witness the named receiver/ACK outcome. Keep `SEC-014.cross_module` MISSING / NOT_RUN.

References: `lib/features/security/login_gate_page_methods_01.dart:67-93`; `lib/core/sync_unified/unified_auto_sync_controller.dart:83-132`; `lib/core/services/direct_control_plane_service_methods_03.dart:194-203`; `lib/core/services/lan_sync_service_io_methods_01.dart:416-462`; `lib/core/services/lan_sync_service_io_methods_03.dart:296-314`; `test/runtime_audit_sync_peer_roundtrip_test.dart:13-65`.
