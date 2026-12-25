import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/shared/sync_monitoring_section.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Host monitoring adopts a linked Direct client into registry',
      (tester) async {
    final directory = await Directory.systemTemp.createTemp(
      'm03-direct-monitoring-restart-',
    );
    addTearDown(() async {
      if (await directory.exists()) await directory.delete(recursive: true);
    });
    final databaseFile = File('${directory.path}/monitoring.sqlite');
    final fixture = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    final hostDeviceId = fixture.store.sync.deviceId;
    const clientDeviceId = 'm03-w1-direct-monitoring-client';
    const existingClientDeviceId = 'm03-w1-direct-monitoring-known-client';
    final previousSeenAt = DateTime.utc(2035, 6, 1);
    final reportedSeenAt = DateTime.utc(2036, 6, 1, 12);
    await LanSyncSettings.load()
        .copyWith(
          hostRegistry: <String, HostRegistryDevice>{
            existingClientDeviceId: HostRegistryDevice(
              clientDeviceId: existingClientDeviceId,
              deviceToken: 'm03-existing-direct-token',
              hostDeviceId: hostDeviceId,
              deviceName: 'Old Direct client name',
              lastSeenAt: previousSeenAt,
            ),
          },
        )
        .save();
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"m03-w1-direct-monitoring-account-token"}',
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var deviceListRequests = 0;
    server.listen((request) async {
      if (request.uri.path == '/api/sync/devices') {
        deviceListRequests += 1;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'devices': <Object?>[
            <String, Object?>{
              'deviceId': existingClientDeviceId,
              'deviceName': 'Refreshed Direct client name',
              'platform': 'windows',
              'role': 'client',
              'transport': 'direct',
              'lastSeenAt': reportedSeenAt.toIso8601String(),
              'hostDeviceId': hostDeviceId,
              'online': true,
              'revoked': false,
            },
            <String, Object?>{
              'deviceId': clientDeviceId,
              'deviceName': 'M03 linked Direct client',
              'platform': 'windows',
              'role': 'client',
              'transport': 'direct',
              'lastSeenAt': '2036-06-01T12:00:00.000Z',
              'hostDeviceId': hostDeviceId,
              'online': true,
              'revoked': false,
            },
          ],
        }));
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });
    await VpsControlPlaneSettings(
      enabled: true,
      apiBaseUrl: 'http://127.0.0.1:${server.port}',
    ).save();
    await DirectSyncSettings(
      apiBaseUrl: 'http://127.0.0.1:${server.port}',
      peerDeviceId: '',
      setupComplete: false,
    ).save();
    m03UseWideView(tester);

    await tester.pumpWidget(
      m03App(SyncMonitoringSection(store: fixture.store)),
    );
    await tester.pumpAndSettle();

    final registry = LanSyncSettings.load().hostRegistry;
    expect(deviceListRequests, greaterThanOrEqualTo(1));
    expect(registry, contains(clientDeviceId));
    expect(registry[clientDeviceId]?.deviceName, 'M03 linked Direct client');
    expect(registry[clientDeviceId]?.hostDeviceId, hostDeviceId);
    expect(registry[clientDeviceId]?.source, 'direct_pairing_claim');
    expect(
      registry[existingClientDeviceId]?.deviceName,
      'Refreshed Direct client name',
    );
    expect(registry[existingClientDeviceId]?.lastSeenAt, reportedSeenAt);
    expect(
      registry[existingClientDeviceId]?.lastSeenAt,
      isNot(previousSeenAt),
    );
    final tr = AppLocalizations.of(
      tester.element(find.byType(SyncMonitoringSection)),
    );
    await tester.tap(find.text(tr.text('sync_monitoring_diagnostics')));
    await tester.pumpAndSettle();
    await tester.tap(find.byTooltip(tr.text('refresh')).first);
    await tester.pumpAndSettle();
    expect(deviceListRequests, greaterThan(1));
    expect(
      LanSyncSettings.load().hostRegistry.keys.toSet(),
      <String>{clientDeviceId, existingClientDeviceId},
    );
    final rawSettings = LocalDatabaseService.getString(LanSyncSettings.storageKey);
    expect(rawSettings, isNotNull);
    final physicalSettings = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = '${LanSyncSettings.storageKey}'",
    ).getSingle();
    expect(physicalSettings.read<String>('value'), rawSettings);
    final persisted = jsonDecode(rawSettings!) as Map<String, dynamic>;
    final persistedRegistry =
        persisted['hostRegistry'] as Map<String, dynamic>;
    expect(persistedRegistry[clientDeviceId], <String, Object?>{
      'clientDeviceId': clientDeviceId,
      'deviceToken': '',
      'hostDeviceId': hostDeviceId,
      'deviceName': 'M03 linked Direct client',
      'status': 'active',
      'source': 'direct_pairing_claim',
      'pairedAt': reportedSeenAt.toIso8601String(),
      'lastSeenAt': reportedSeenAt.toIso8601String(),
      'lastSyncAt': null,
    });

    await tester.pumpWidget(m03App(const SizedBox.shrink()));
    await tester.pumpAndSettle();
    await fixture.close();
    final reopened = (await tester.runAsync(
      () => M03Fixture.open(file: databaseFile),
    ))!;
    addTearDown(reopened.close);
    expect(
      LanSyncSettings.load().hostRegistry[clientDeviceId]?.deviceName,
      'M03 linked Direct client',
    );
    expect(
      LanSyncSettings.load()
          .hostRegistry[existingClientDeviceId]
          ?.deviceName,
      'Refreshed Direct client name',
    );
  });
}
