import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

// These are static contract witnesses. Direct mutation endpoint readback,
// process restart persistence, and live two-client concurrency remain NOT_RUN.
const _directMutationRuntimeGate = 'NOT_RUN';
const _directMutationExternalScope =
    'No supported active Direct mutation receiver/readback is present; configured Direct axes are external-only and make no remote mutation claim.';
const _localOnlyAuthorityScope =
    'When Direct control-plane settings are absent, local SyncDeviceAccessStore policy is the app-owned LAN authority read by lan_sync_service_io_methods_01.dart.';
const _directMutationQueueRows =
    'AUX-075:18,19,20,21,22,23; AUX-076:24,25,26; SYS-024:27,28; SYS-025:29,30; SYS-026:31';
const _directMutationWitnessPath =
    'test/runtime_audit_t01c_next_legacy_direct_monitoring_test.dart';
const _directMutationWitnessSelectors =
    'service methods setDeviceSuspended/revokeDevice/deleteDeviceRecord/repairLegacyDirectDeviceLinks; both monitoring surfaces _loadAndAdoptDirectDevices and device action methods';
const _registryReadRuntimeGate = 'NOT_RUN';
const _registryReadSelector =
    'DirectDevicesResult.readSucceeded set only on the HTTP 2xx decode path; both monitor loaders guard _adoptDirectRegistryDevices';
const _registryReadDurableClaim =
    'Failed/invalid list responses do not call adoption or save LanSyncSettings; no runtime durable reopen was performed.';

String _method(String path, String declarationPrefix) => extractDartMethodSource(
      readDartLibrarySource(path),
      declarationPrefix,
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('retired Direct repair and device mutation routes reject without dispatch', () {
    final servicePath = 'lib/core/services/direct_control_plane_service_methods_04.dart';
    final service03Path = 'lib/core/services/direct_control_plane_service_methods_03.dart';
    final retiredMethods = <String, String>{
      '$servicePath#repair':
          'Future<DirectSyncResult> repairLegacyDirectDeviceLinks(',
      '$service03Path#suspend': 'Future<DirectSyncResult> setDeviceSuspended(',
      '$service03Path#revoke': 'Future<DirectSyncResult> revokeDevice(',
      '$service03Path#delete': 'Future<DirectSyncResult> deleteDeviceRecord(',
    };
    for (final entry in retiredMethods.entries) {
      final parts = entry.key.split('#');
      final method = _method(parts.first, entry.value);
      expect(method, contains('ok: false'));
      expect(method, isNot(contains('_client.')));
      expect(method, isNot(contains('settings.endpoint(')));
    }

    // Identical direct calls always receive the same explicit rejection. No
    // authority path is fabricated to claim concurrency or replay success.
    final suspend = _method(service03Path,
        'Future<DirectSyncResult> setDeviceSuspended(');
    final revoke = _method(service03Path,
        'Future<DirectSyncResult> revokeDevice(');
    final delete = _method(service03Path,
        'Future<DirectSyncResult> deleteDeviceRecord(');
    expect(suspend, contains('Direct device suspend/resume is retired.'));
    expect(revoke, contains('Direct device revoke is retired.'));
    expect(delete, contains('Direct device record removal is retired.'));
    expect(_directMutationRuntimeGate, 'NOT_RUN');
    expect(_directMutationExternalScope, contains('external-only'));
    expect(_localOnlyAuthorityScope, contains('app-owned LAN authority'));
    final lanAuthority = readDartLibrarySource(
      'lib/core/services/lan_sync_service_io_methods_01.dart',
    );
    expect(lanAuthority, contains('SyncDeviceAccessStore.isSuspended(deviceId)'));
    expect(lanAuthority, contains('SyncDeviceAccessStore.isDeleted(deviceId)'));
    expect(lanAuthority, contains('SyncDeviceAccessStore.isWipePending(deviceId)'));
    expect(_directMutationQueueRows, contains('SYS-025:29,30'));
    expect(_directMutationWitnessPath,
        'test/runtime_audit_t01c_next_legacy_direct_monitoring_test.dart');
  });

  test('both monitoring surfaces preserve local state after retired route rejection', () {
    for (final path in <String>[
      'lib/features/settings/settings_page_sync_monitoring.dart',
      'lib/features/shared/sync_monitoring_section_split_01.dart',
    ]) {
      final load = _method(
        path,
        'Future<_DirectMonitoringSnapshot> _loadAndAdoptDirectDevices(',
      );
      expect(load, isNot(contains('repairLegacyDirectDeviceLinks(')));

      final toggle = _method(path, 'Future<void> _toggleSuspend(');
      expect(toggle, contains('requirePermission(AppPermission.syncManage)'));
      expect(toggle, contains('if (directSettings.isConfigured)'));
      expect(toggle, contains('serializeMonitoringStateWrite('));
      expect(toggle.indexOf('if (!result.ok)'),
          lessThan(toggle.indexOf('SyncDeviceAccessStore.')));
      expect(toggle, contains('SyncDeviceAccessStore.suspend(deviceId)'));

      final delete = _method(path, 'Future<void> _deleteDevice(');
      expect(delete, contains('requirePermission(AppPermission.syncManage)'));
      expect(delete, contains('isConfigured)'));
      expect(delete, contains('serializeMonitoringStateWrite('));
      expect(delete.indexOf('if (!result.ok)'),
          lessThan(delete.indexOf('SyncDeviceAccessStore.markWipePending(')));

      final permanentDelete = _method(path, 'Future<void> _permanentDeleteDevice(');
      expect(permanentDelete,
          contains('requirePermission(AppPermission.syncManage)'));
      expect(permanentDelete, contains('serializeMonitoringStateWrite('));
      expect(permanentDelete.indexOf('if (!result.ok)'),
          lessThan(permanentDelete.indexOf('_permanentlyDeleteDeviceRecord(')));
    }
  });

  test('registry adoption is host and permission scoped, staged, and serialized', () {
    for (final path in <String>[
      'lib/features/settings/settings_page_sync_monitoring.dart',
      'lib/features/shared/sync_monitoring_section_split_01.dart',
    ]) {
      final adoption = _method(path,
          'Future<void> _adoptDirectRegistryDevices(');
      expect(adoption, contains('hasPermission(AppPermission.syncManage)'));
      expect(adoption, contains('if (!identity.isHost) return'));
      expect(adoption, contains('serializeMonitoringStateWrite('));
      expect(adoption.indexOf('serializeMonitoringStateWrite('),
          lessThan(adoption.indexOf('LanSyncSettings.load()')));
      expect(adoption, contains('device.revoked'));
      expect(adoption, contains("device.role.trim().toLowerCase() == 'host'"));
      expect(adoption,
          contains('device.hostDeviceId.trim() != hostDeviceId'));
      expect(adoption, contains('deviceName:'));
      expect(adoption, contains('lastSeenAt:'));
      expect(adoption, contains('if (changed) await settings.save()'));
      expect(adoption, isNot(contains('SyncDeviceAccessStore.')));
      expect(adoption, isNot(contains('recordPeerSyncResult(')));
      expect(adoption, isNot(contains('send')));
    }

    final serializer = _method(
      'lib/core/services/direct_control_plane_service.dart',
      'static Future<void> serializeMonitoringRegistryWrite(',
    );
    expect(serializer, contains('_monitoringStateWrites[key]'));
    expect(serializer, contains('previous.then<void>'));
    expect(serializer, contains('identical(_monitoringRegistryWrites[key], next)'));
    expect(_directMutationRuntimeGate, 'NOT_RUN');
    expect(_directMutationWitnessSelectors,
        contains('both monitoring surfaces'));
  });

  test('failed registry reads skip adoption and preserve the staged preimage', () {
    final resultType = _method(
      'lib/core/services/direct_control_plane_service.dart',
      'class DirectDevicesResult {',
    );
    expect(resultType, contains('this.readSucceeded = false'));

    final listMethod = _method(
      'lib/core/services/direct_control_plane_service_methods_04.dart',
      'Future<DirectDevicesResult> listDevicesWithLimit(',
    );
    expect(listMethod, contains('readSucceeded: true'));
    expect(listMethod, contains('statusCode < 200 || response.statusCode >= 300'));
    expect(listMethod, contains('return const DirectDevicesResult(devices: <DirectDeviceStatus>[])'));

    for (final path in <String>[
      'lib/features/settings/settings_page_sync_monitoring.dart',
      'lib/features/shared/sync_monitoring_section_split_01.dart',
    ]) {
      final load = _method(
        path,
        'Future<_DirectMonitoringSnapshot> _loadAndAdoptDirectDevices(',
      );
      expect(load, contains('if (result.readSucceeded)'));
      expect(load.indexOf('if (result.readSucceeded)'),
          lessThan(load.indexOf('_adoptDirectRegistryDevices(devices)')));
    }

    expect(_registryReadRuntimeGate, 'NOT_RUN');
    expect(_registryReadSelector, contains('HTTP 2xx decode path'));
    expect(_registryReadDurableClaim,
        contains('no runtime durable reopen was performed'));
  });

  test('failed Direct registry read leaves local monitoring settings byte-identical',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response.statusCode = HttpStatus.serviceUnavailable;
      request.response.write('{"ok":false,"error":"controlled unavailable"}');
      await request.response.close();
    });
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"fixture-account-token"}',
    );
    final beforeSettings = LanSyncSettings(
      host: '127.0.0.1',
      port: 8700,
      autoSyncEnabled: true,
      hostModeEnabled: true,
      setupComplete: true,
      pairedDevices: const <String, String>{'retained-local-client': 'opaque'},
    );
    await beforeSettings.save();
    final before = LocalDatabaseService.getString(LanSyncSettings.storageKey);
    final settings = VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'http://${server.address.address}:${server.port}',
    );
    final result = await DirectControlPlaneService(fixture.store)
        .listDevicesWithLimit(settings);
    expect(result.readSucceeded, isFalse);
    expect(result.devices, isEmpty);
    expect(LocalDatabaseService.getString(LanSyncSettings.storageKey), before);
  });
}
