import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/shared/sync_monitoring_section.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/models/user_role.dart';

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

    // Pin the actual Settings caller to the shared monitoring widget and the
    // active refresh method. The retired repair method is not part of this
    // mounted route; its existing service witness below covers the rejected
    // configured-authority call and durable no-mutation readback.
    final settingsSections = readDartLibrarySource(
      'lib/features/settings/settings_page_sections.dart',
    );
    final syncCards = _method(
      'lib/features/settings/settings_page_sections.dart',
      'List<Widget> _syncCards(',
    );
    expect(settingsSections, contains('SyncMonitoringSection(store: store)'));
    expect(syncCards, contains('SyncMonitoringSection(store: store)'));
    final activeRefresh = _method(
      'lib/features/shared/sync_monitoring_section_split_01.dart',
      'void _refreshDirectDevices()',
    );
    expect(activeRefresh, contains('_loadAndAdoptDirectDevices(controlPlaneSettings)'));
    expect(activeRefresh, isNot(contains('repairLegacyDirectDeviceLinks(')));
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

  test('AUX-075 retired Direct actions leave persisted LAN links unchanged after reopen',
      () async {
    final directory = await Directory.systemTemp.createTemp(
      't01c-aux075-retired-direct-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/business.sqlite');
    final secure = <String, String>{};
    var fixture = await M03Fixture.open(
      file: databaseFile, secureStorageValues: secure,
    );
    expect(fixture.store.runtime.identity.isHost, isTrue);
    expect(fixture.store.security.hasPermission(AppPermission.syncManage), isTrue);
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var remoteRequests = 0;
    server.listen((request) async {
      remoteRequests++;
      request.response.statusCode = HttpStatus.ok;
      request.response.write('{"ok":true}');
      await request.response.close();
    });

    final settings = LanSyncSettings(
      host: '127.0.0.1',
      port: 8700,
      autoSyncEnabled: true,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      pairedDevices: const <String, String>{
        'retained-client': 'lan-device-secret',
        'unrelated-client': 'different-lan-binding',
      },
      hostRegistry: const <String, HostRegistryDevice>{
        'retained-client': HostRegistryDevice(
          clientDeviceId: 'retained-client',
          deviceToken: 'lan-device-secret',
          hostDeviceId: 'fixture-device',
          deviceName: 'Retained LAN client',
          status: 'active',
          source: 'manual',
        ),
      },
    );
    await settings.save();
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"fixture-configured-host-grant","directSyncEnabled":true}',
    );
    final settingsBytes = LocalDatabaseService.getString(LanSyncSettings.storageKey);
    final before = await fixture.database.customSelect(
      'SELECT key, value FROM local_key_values ORDER BY key',
    ).get();
    final identityBefore = fixture.store.runtime.identity.toJson();
    Future<Map<String, List<Map<String, Object?>>>> syncRows() async => {
      for (final table in ['sync_events', 'pending_sync_changes', 'sync_queue'])
        table: (await fixture.database.customSelect(
          'SELECT * FROM $table ORDER BY rowid',
        ).get()).map((row) => row.data).toList(),
    };
    final syncBefore = await syncRows();
    final controlPlane = VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'http://${server.address.address}:${server.port}',
    );
    expect(controlPlane.isConfigured, isTrue);
    final service = DirectControlPlaneService(fixture.store);

    final results = await Future.wait<DirectSyncResult>(<Future<DirectSyncResult>>[
      service.repairLegacyDirectDeviceLinks(
        controlPlane,
        clientDeviceIds: const <String>['retained-client', 'unknown-client'],
      ),
      service.repairLegacyDirectDeviceLinks(
        controlPlane,
        clientDeviceIds: const <String>['retained-client', 'unknown-client'],
      ),
      service.setDeviceSuspended(controlPlane, 'retained-client', suspended: true),
      service.setDeviceSuspended(controlPlane, 'unknown-client', suspended: false),
      service.revokeDevice(controlPlane, 'retained-client'),
      service.deleteDeviceRecord(controlPlane, 'unknown-client'),
      service.revokeDevice(controlPlane, 'retained-client'),
      service.deleteDeviceRecord(controlPlane, 'retained-client'),
    ]);
    expect(results.every((result) => !result.ok), isTrue);
    expect(results.map((result) => result.message), containsAll(<String>[
      'Legacy Direct device link repair is retired.',
      'Direct device suspend/resume is retired.',
      'Direct device revoke is retired.',
      'Direct device record removal is retired.',
    ]));
    expect(results[0].message, results[1].message);
    expect(results[2].message, results[3].message);
    expect(results[4].message, results[6].message);
    expect(results[5].message, results[7].message);
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(SyncDeviceAccessStore.isSuspended('retained-client'), isFalse);
    expect(SyncDeviceAccessStore.isDeleted('retained-client'), isFalse);
    expect(SyncDeviceAccessStore.isWipePending('retained-client'), isFalse);
    expect(await syncRows(), syncBefore);
    expect(remoteRequests, 0,
        reason: 'retired Direct actions do not call a configured-looking authority');
    expect(LocalDatabaseService.getString(LanSyncSettings.storageKey), settingsBytes);
    final after = await fixture.database.customSelect(
      'SELECT key, value FROM local_key_values ORDER BY key',
    ).get();
    expect(after.map((row) => row.data).toList(),
        before.map((row) => row.data).toList());
    await fixture.close();

    fixture = await M03Fixture.open(file: databaseFile,
      secureStorageValues: secure, preserveExistingIdentity: true,
    );
    expect(fixture.store.runtime.identity.toJson(), identityBefore);
    expect(LocalDatabaseService.getString(LanSyncSettings.storageKey), settingsBytes);
    final reopened = LanSyncSettings.load();
    expect(reopened.hostRegistry.keys, ['retained-client']);
    expect(reopened.pairedDevices.keys,
        unorderedEquals(['retained-client', 'unrelated-client']));
    expect(reopened.pairedDevices['unrelated-client'], 'different-lan-binding');
    expect(reopened.pairedDevices['retained-client'], 'lan-device-secret');
    expect(reopened.hostRegistry['retained-client']?.deviceName,
        'Retained LAN client');
    expect(remoteRequests, 0);
    await fixture.close();
  });

  test('AUX-076.sync local LAN monitoring guard does not create business sync events',
      () async {
    final directory = await Directory.systemTemp.createTemp(
      't01c-a06-lan-monitor-guard-',
    );
    addTearDown(() => directory.delete(recursive: true));
    final databaseFile = File('${directory.path}/business.sqlite');
    var fixture = await M03Fixture.open(file: databaseFile);
    const deviceId = 'a06-local-monitor-client';
    Future<Map<String, int>> businessSyncCounts() async {
      final tables = <String>[
        'sync_events',
        'pending_sync_changes',
        'sync_queue',
      ];
      final counts = <String, int>{};
      for (final table in tables) {
        final rows = await fixture.database.customSelect(
          'SELECT COUNT(*) AS row_count FROM $table',
        ).getSingle();
        counts[table] = (rows.read<num>('row_count')).toInt();
      }
      return counts;
    }

    final syncPreimage = await businessSyncCounts();
    expect(SyncDeviceAccessStore.isSuspended(deviceId), isFalse);
    await SyncDeviceAccessStore.suspend(deviceId);
    expect(SyncDeviceAccessStore.isSuspended(deviceId), isTrue);
    expect(await businessSyncCounts(), syncPreimage,
        reason: 'persisted local suspend does not append an event before reopen');
    await fixture.close();

    fixture = await M03Fixture.open(file: databaseFile);
    expect(SyncDeviceAccessStore.isSuspended(deviceId), isTrue,
        reason: 'LAN authorization reads the persisted local suspend guard');
    await SyncDeviceAccessStore.resume(deviceId);
    expect(SyncDeviceAccessStore.isSuspended(deviceId), isFalse);
    expect(await businessSyncCounts(), syncPreimage,
        reason: 'local monitoring policy does not enqueue peer or business sync events');
    await fixture.close();

    final lanAuthority = readDartLibrarySource(
      'lib/core/services/lan_sync_service_io_methods_01.dart',
    );
    expect(lanAuthority, contains('SyncDeviceAccessStore.isSuspended(deviceId)'));
    expect(lanAuthority, contains('SyncDeviceAccessStore.isDeleted(deviceId)'));
    expect(lanAuthority, contains('SyncDeviceAccessStore.isWipePending(deviceId)'));
  });

  testWidgets(
      'AUX-075 same-cardinality legacy registry migration persists through empty Direct response and reopen',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp(
      't01c-aux075-empty-direct-migration-',
    );
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    final databaseFile = File('${directory.path}/business.sqlite');
    final secure = <String, String>{};
    var fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile, secureStorageValues: secure),
    ))!;
    addTearDown(() async {
      await tester.runAsync(fixture.close);
    });
    final hostDeviceId = fixture.store.sync.deviceId;
    const clientDeviceId = 'a06-legacy-paired-empty-direct';
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 8700,
      autoSyncEnabled: true,
      hostModeEnabled: true,
      setupComplete: true,
      mode: LanSyncDeviceMode.host,
      pairedDevices: const <String, String>{
        clientDeviceId: 'a06-legacy-client-token',
      },
      hostRegistry: const <String, HostRegistryDevice>{},
    ).save();
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"a06-empty-direct-account-token"}',
    );

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var deviceListRequests = 0;
    server.listen((request) async {
      if (request.uri.path == '/api/sync/devices') {
        deviceListRequests += 1;
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"devices":[]}');
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
    final endpoint = 'http://127.0.0.1:${server.port}';
    await VpsControlPlaneSettings(enabled: true, apiBaseUrl: endpoint).save();
    await DirectSyncSettings(
      apiBaseUrl: endpoint,
      peerDeviceId: '',
      setupComplete: false,
    ).save();
    m03UseWideView(tester);

    await tester.pumpWidget(
      m03App(SyncMonitoringSection(store: fixture.store)),
    );
    await tester.pumpAndSettle();
    expect(deviceListRequests, greaterThanOrEqualTo(1));
    expect(
      LanSyncSettings.load().hostRegistry[clientDeviceId]?.hostDeviceId,
      hostDeviceId,
    );

    await tester.pumpWidget(m03App(const SizedBox.shrink()));
    await tester.pumpAndSettle();
    await fixture.close();
    fixture = (await tester.runAsync(
      () => M03Fixture.open(
        file: databaseFile,
        secureStorageValues: secure,
        preserveExistingIdentity: true,
      ),
    ))!;
    expect(fixture.store.sync.deviceId, hostDeviceId);
    expect(
      LanSyncSettings.load().hostRegistry[clientDeviceId]?.hostDeviceId,
      hostDeviceId,
    );
  });
}
