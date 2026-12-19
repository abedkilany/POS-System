import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';

import 'helpers/dart_library_source.dart';

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

void main() {
  test(
    'suspending and resuming a sync device require permission and preserve transport state',
    () {
      final source = _library(
        'lib/features/settings/settings_page_sync_monitoring.dart',
      );
      final toggle = _method(
        source,
        'Future<void> _toggleSuspend(String deviceId, bool suspended)',
      );

      expect(toggle, contains('requirePermission(AppPermission.syncManage)'));
      expect(toggle, contains('final shouldResume = suspended'));
      expect(toggle, contains('if (shouldResume)'));
      expect(toggle, contains('SyncDeviceAccessStore.resume(deviceId)'));
      expect(toggle, contains('SyncDeviceAccessStore.suspend(deviceId)'));
      expect(toggle, contains('if (directSettings.isConfigured)'));
      expect(toggle, contains('suspended: !shouldResume'));
      expect(toggle, contains('if (mounted) setState(() {})'));
      expect(toggle, isNot(contains('resetCursor')));
    },
  );

  test(
    'device deletion confirms first, marks wipe pending, and revokes configured Direct access',
    () {
      final source = _library(
        'lib/features/settings/settings_page_sync_monitoring.dart',
      );
      final remove = _method(source, 'Future<void> _deleteDevice(String deviceId)');

      expect(remove, contains('requirePermission(AppPermission.syncManage)'));
      expect(remove, contains('showDialog<bool>'));
      expect(remove, contains('if (confirmed != true) return;'));
      expect(remove, contains('SyncDeviceAccessStore.markWipePending(deviceId'));
      expect(remove, contains('if (directSettings.isConfigured)'));
      expect(remove, contains('.revokeDevice(directSettings, deviceId)'));
      expect(remove, contains("tr.text('sync_wipe_pending')"));
      expect(remove, contains('await _refresh()'));
    },
  );

  test(
    'permanent device deletion confirms and removes local peer state before optional remote record deletion',
    () {
      final source = _library(
        'lib/features/settings/settings_page_sync_monitoring.dart',
      );
      final remove = _method(
        source,
        'Future<void> _permanentDeleteDevice(String deviceId)',
      );
      final removeLocal = _method(
        source,
        'Future<void> _permanentlyDeleteDeviceRecord(String deviceId)',
      );

      expect(remove, contains('requirePermission(AppPermission.syncManage)'));
      expect(remove, contains('if (confirmed != true) return;'));
      expect(remove, contains('await _permanentlyDeleteDeviceRecord(deviceId)'));
      expect(remove, contains('.deleteDeviceRecord(directSettings, deviceId)'));
      expect(removeLocal, contains('final id = deviceId.trim()'));
      expect(removeLocal, contains('if (id.isEmpty) return;'));
      expect(removeLocal, contains('..remove(id)'));
      expect(removeLocal, contains('SyncDeviceStateStore.removePeerState(id)'));
      expect(removeLocal, contains('SyncDeviceAccessStore.markDeleted(id'));
    },
  );

  test(
    'clearing sync trace preserves other diagnostics and the UI disables empty actions',
    () {
      final ui = _library(
        'lib/features/shared/sync_monitoring_section_split_01.dart',
      );
      expect(ui, contains("line.contains('[SYNC_TRACE]')"));
      expect(
        ui,
        contains('onPressed: text.isEmpty'),
      );
      expect(ui, contains('SyncDiagnosticsLog.clearSyncTrace'));

      final previous = SyncDiagnosticsLog.lines.value;
      addTearDown(() => SyncDiagnosticsLog.lines.value = previous);
      SyncDiagnosticsLog.lines.value = <String>[
        '[INFO] keep this diagnostic',
        '[SYNC_TRACE] remove this entry',
        '[DIRECT_WEBRTC] keep this connection entry',
      ];

      SyncDiagnosticsLog.clearSyncTrace();

      expect(
        SyncDiagnosticsLog.lines.value,
        <String>[
          '[INFO] keep this diagnostic',
          '[DIRECT_WEBRTC] keep this connection entry',
        ],
      );
    },
  );

  test(
    'LAN Host revocation wipe trigger is documented without invoking a reset',
    () {
      final source = _library(
        'lib/core/services/lan_sync_service_io_methods_03.dart',
      );
      final handler = _method(
        source,
        'Future<LanSyncResult?> _handleLanAccessResponse(int statusCode, String body',
      );
      final acknowledgement = _method(
        source,
        'Future<void> _confirmLanWipe(String host',
      );

      expect(handler, contains('if (body.trim().isEmpty) return null'));
      expect(handler, contains("decoded['wipeRequired'] == true"));
      expect(handler, contains("decoded['action'] == 'wipe_local_data'"));
      expect(handler, contains('await _confirmLanWipe(host'));
      expect(
        handler,
        contains('factoryResetLocalDevice(enforcePermission: false)'),
      );
      expect(handler, contains('Device deleted by Host. Local data was wiped.'));
      expect(acknowledgement, contains("'/device-wipe-ack'"));
      expect(acknowledgement, contains("'deviceToken': deviceToken"));
      expect(acknowledgement, contains('catch (_)'));
    },
  );
}
