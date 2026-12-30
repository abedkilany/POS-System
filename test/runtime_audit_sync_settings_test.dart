import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

String _callbackBlock(String source, String marker) =>
    extractDartBlockAfter(source, marker);

void main() {
  test(
    'LAN and Direct connect flows validate the pairing target and preserve the other active transport',
    () {
      final connect = _method(
        _library('lib/features/settings/settings_page_sync_connect_dialog.dart'),
        'Future<void> _openConnectToStoreDialog(',
      );

      expect(connect, contains('requirePermission(AppPermission.syncManage)'));
      expect(connect, contains('value: SyncMode.lanOnly'));
      expect(connect, contains('value: SyncMode.directConnected'));
      expect(connect, contains('if (isLan)'));
      expect(connect, contains('claimPairingCode('));
      expect(connect, contains('UnifiedSyncFactory.directEngine('));
      expect(connect, contains('_validateExpectedPairingTarget('));
      expect(connect, contains('_validateAgainstExistingClientIdentity('));
      expect(connect, contains("setActiveSyncTransport('direct')"));
      expect(connect, contains("setActiveSyncTransport('lan')"));
      expect(connect, contains('dialogBusy ? tr.text'));
    },
  );

  test(
    'manual sync requires sync permission and routes to the active transport',
    () {
      final operations =
          _library('lib/features/settings/settings_page_sync_operations.dart');
      final syncNow = _callbackBlock(
        operations,
        'Future<void> _syncNow() => _run(() async',
      );

      expect(syncNow, contains('requirePermission(AppPermission.syncManage)'));
      expect(syncNow, contains("activeSyncTransportNormalized == 'direct'"));
      expect(syncNow, contains("activeSyncTransportNormalized == 'lan'"));
      expect(syncNow, contains('UnifiedSyncFactory.directEngine('));
      expect(syncNow, contains('_directEngine(enabled: true).syncNow('));
      expect(syncNow, contains('_lanEngine().syncNow('));
      expect(syncNow, contains('if (!result.ok)'));
      expect(syncNow, contains('no_sync_mode_enabled'));
    },
  );

  test(
    'connection testing dispatches by device role and active transport',
    () {
      final configuration = _library(
          'lib/features/settings/settings_page_sync_configuration.dart');
      final operations =
          _library('lib/features/settings/settings_page_sync_operations.dart');
      final route = _method(
        configuration,
        'Future<void> _testCurrentConnection(',
      );
      final direct = _callbackBlock(
        operations,
        'Future<void> _testDirectConnection() => _run(() async',
      );
      final lan = _callbackBlock(
        operations,
        'Future<void> _testHostConnection() => _run(() async',
      );

      expect(route, contains('identity.isHost'));
      expect(route, contains('_testPairedClientConnections()'));
      expect(route, contains("_runtimeClientTransport() == 'direct'"));
      expect(route, contains('_testDirectConnection()'));
      expect(route, contains('_testHostConnection()'));
      expect(direct, contains('UnifiedSyncFactory.directEngine(widget.store)'));
      expect(direct, contains('.testConnection()'));
      expect(direct, contains('if (!result.ok)'));
      expect(lan, contains('_lanEngine(lan.copyWith(host: host, port: _lanPort))'));
      expect(lan, contains('.testConnection()'));
      expect(lan, contains('connection_ok'));
    },
  );

  test(
    'host-transfer request reaches local sync state and configured Direct control plane',
    () {
      final source =
          _library('lib/features/settings/settings_page_sync_pairing_actions.dart');
      final request = _callbackBlock(
        source,
        'Future<void> _requestHostTransfer() => _run(() async',
      );

      expect(request, contains('widget.store.sync.requestHostTransfer('));
      expect(request, contains('_directSettings(enabled: true)'));
      expect(request, contains('_controlPlaneService().requestHostTransfer('));
      expect(request, contains('direct.apiBaseUrl.trim().isNotEmpty'));
      expect(request, contains('host_transfer_request_created'));
    },
  );

  test(
    'host-transfer approval validates permission and device ID before confirmed local and Direct approval',
    () {
      final source =
          _library('lib/features/settings/settings_page_sync_pairing_actions.dart');
      final approve = _callbackBlock(
        source,
        'Future<void> _approveHostTransferFromUi() => _run(() async',
      );

      expect(approve, contains('requirePermission(AppPermission.syncManage)'));
      expect(approve, contains('_transferDeviceController.text.trim()'));
      expect(approve, contains('if (deviceId.isEmpty)'));
      expect(approve, contains('barrierDismissible: false'));
      expect(approve, contains('if (confirmed != true) return;'));
      expect(approve, contains('_controlPlaneService()'));
      expect(approve, contains('.approveHostTransfer(direct, deviceId)'));
      expect(approve, contains('widget.store.sync.approveHostTransfer(deviceId)'));
      expect(approve, contains('_deviceRole = DeviceRole.host'));
    },
  );

  test(
    'host-transfer activation requires permission and updates both available authorities',
    () {
      final source =
          _library('lib/features/settings/settings_page_sync_pairing_actions.dart');
      final activate = _callbackBlock(
        source,
        'Future<void> _activateApprovedHostTransferFromUi() => _run(() async',
      );

      expect(activate, contains('requirePermission(AppPermission.syncManage)'));
      expect(activate, contains('_controlPlaneService().activateHostTransfer(direct)'));
      expect(activate, contains('widget.store.sync.activateApprovedHostTransfer()'));
      expect(activate, contains('_deviceRole = DeviceRole.host'));
      expect(activate, contains('host_transfer_activated_now_host'));
    },
  );

  test(
    'LAN pairing-code generation requires an enabled Host and saves expiry state',
    () {
      final source =
          _library('lib/features/settings/settings_page_sync_pairing_actions.dart');
      final generate = _method(source, 'Future<void> _generateLanToken(');

      expect(generate, contains('requirePermission(AppPermission.syncManage)'));
      expect(generate, contains('identity.isHost'));
      expect(generate, contains('savedLan.setupComplete'));
      expect(generate, contains('savedLan.isHost'));
      expect(generate, contains('enable_lan_before_pairing_code'));
      expect(generate, contains('createPairingCode(ttlMinutes: _pairingCodeLifetime.inMinutes)'));
      expect(generate, contains('if (!result.ok)'));
      expect(generate, contains('_latestLanPairingConsumed = false'));
      expect(generate, contains('_lanPairingExpiryStorageKey'));
      expect(generate, contains('_showLanPairingCode = true'));
    },
  );

  test(
    'Direct pairing-code generation requires an enabled Host and persists code and expiration',
    () {
      final source =
          _library('lib/features/settings/settings_page_sync_pairing_actions.dart');
      final generate = _callbackBlock(
        source,
        'Future<void> _createDirectPairingCode() => _run(() async',
      );

      expect(generate, contains('requirePermission(AppPermission.syncManage)'));
      expect(generate, contains('!_directEnabled'));
      expect(generate, contains('!_effectiveDirectEnabled'));
      expect(generate, contains('!identity.isDirectEnabled'));
      expect(generate, contains('!identity.isHost'));
      expect(generate, contains('settings.apiBaseUrl.trim().isEmpty'));
      expect(generate, contains('UnifiedSyncFactory.directEngine(widget.store)'));
      expect(generate, contains('DirectPairingIntentStore.loadOrCreate(widget.store)'));
      expect(generate, contains('requestId: requestId'));
      expect(generate, contains('_directPairingCodeStorageKey'));
      expect(generate, contains('_directPairingExpiryStorageKey'));
      expect(generate, contains('_latestDirectPairingConsumed = false'));
    },
  );

  test(
    'clearing invalid pending sync changes requires permission and confirmation and skips an empty queue',
    () {
      final source =
          _library('lib/features/settings/settings_page_sync_pairing_actions.dart');
      final clear = _method(source, 'Future<void> _clearInvalidPendingChanges(');

      expect(clear, contains('requirePermission(AppPermission.syncManage)'));
      expect(clear, contains('final pendingCount = widget.store.sync.pendingCount'));
      expect(clear, contains('if (pendingCount == 0) return;'));
      expect(clear, contains('if (confirmed != true) return;'));
      expect(clear, contains('clearLocalOnlyPendingSyncChanges()'));
      expect(clear, contains('no_sync_settings_pending_found'));
    },
  );

  test(
    'saving sync settings persists role and transport only after permission and configuration checks',
    () {
      final source =
          _library('lib/features/settings/settings_page_sync_configuration.dart');
      final save = _callbackBlock(
        source,
        'Future<void> _saveSyncSettings() => _run(() async',
      );

      expect(save, contains('requirePermission(AppPermission.syncManage)'));
      expect(save, contains('_directSyncPlanDenied'));
      expect(save, contains('updateAppIdentityLocalOnly('));
      expect(save, contains('deviceRole: DeviceRole.host'));
      expect(save, contains('deviceRole: DeviceRole.client'));
      expect(save, contains('_isLanClientConfigured(lanSettings)'));
      expect(save, contains('_isDirectClientConfigured(directSettings)'));
      expect(save, contains('lan_not_configured_cannot_switch'));
      expect(save, contains("setActiveSyncTransport(activeTransport)"));
      expect(save, contains("source: 'sync settings save'"));
    },
  );
}
