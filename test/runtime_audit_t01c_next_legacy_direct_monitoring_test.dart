import 'package:flutter_test/flutter_test.dart';

import 'helpers/dart_library_source.dart';

String _method(String path, String declarationPrefix) => extractDartMethodSource(
      readDartLibrarySource(path),
      declarationPrefix,
    );

void main() {
  test('legacy Direct link repair is rejected without a remote mutation', () {
    final service = _method(
      'lib/core/services/direct_control_plane_service_methods_04.dart',
      'Future<DirectSyncResult> repairLegacyDirectDeviceLinks(',
    );
    for (final path in <String>[
      'lib/features/settings/settings_page_sync_monitoring.dart',
      'lib/features/shared/sync_monitoring_section_split_01.dart',
    ]) {
      final load = _method(
        path,
        'Future<_DirectMonitoringSnapshot> _loadAndAdoptDirectDevices(',
      );
      expect(load, isNot(contains('repairLegacyDirectDeviceLinks(')));
      expect(load, contains('await _adoptDirectRegistryDevices(devices)'));
    }

    expect(service, contains('ok: false'));
    expect(service, contains('Legacy Direct device link repair is retired.'));
    expect(service, isNot(contains('settings.endpoint(')));
    expect(service, isNot(contains('_client.')));
  });

  test('device actions check authorization and remote result before local writes', () {
    for (final entry in <String, String>{
      'lib/features/settings/settings_page_sync_monitoring.dart':
          'Future<void> _toggleSuspend(',
      'lib/features/shared/sync_monitoring_section_split_01.dart':
          'Future<void> _toggleSuspend(',
    }.entries) {
      final toggle = _method(entry.key, entry.value);
      expect(toggle, contains('requirePermission(AppPermission.syncManage)'));
      expect(toggle.indexOf('if (!result.ok)'), lessThan(toggle.indexOf('SyncDeviceAccessStore.')));
    }

    for (final path in <String>[
      'lib/features/settings/settings_page_sync_monitoring.dart',
      'lib/features/shared/sync_monitoring_section_split_01.dart',
    ]) {
      final source = readDartLibrarySource(path);
      final delete = extractDartMethodSource(
        source,
        'Future<void> _deleteDevice(',
      );
      expect(delete, contains('requirePermission(AppPermission.syncManage)'));
      expect(delete.indexOf('if (!result.ok)'),
          lessThan(delete.indexOf('SyncDeviceAccessStore.markWipePending(')));

      final permanentDelete = extractDartMethodSource(
        source,
        'Future<void> _permanentDeleteDevice(',
      );
      expect(permanentDelete,
          contains('requirePermission(AppPermission.syncManage)'));
      expect(permanentDelete.indexOf('if (!result.ok)'),
          lessThan(permanentDelete.indexOf('_permanentlyDeleteDeviceRecord(')));

      final adoption = extractDartMethodSource(
        source,
        'Future<void> _adoptDirectRegistryDevices(',
      );
      expect(adoption, contains('hasPermission(AppPermission.syncManage)'));
      expect(adoption, contains('if (!identity.isHost) return'));
      expect(adoption, contains('device.hostDeviceId.trim() != hostDeviceId'));
    }

    final sharedSource = readDartLibrarySource(
      'lib/features/shared/sync_monitoring_section_split_01.dart',
    );
    expect(sharedSource, contains('store.security.requirePermission(AppPermission.syncManage)'));
    expect(sharedSource, contains('SyncDeviceAccessStore.markWipePending(deviceId'));
    expect(sharedSource, contains('_permanentlyDeleteDeviceRecord(deviceId)'));
  });
}
