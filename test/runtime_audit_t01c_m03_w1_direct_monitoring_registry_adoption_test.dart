import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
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
    final rawSettings = LocalDatabaseService.getString(LanSyncSettings.storageKey);
    expect(rawSettings, isNotNull);
    final persisted = jsonDecode(rawSettings!) as Map<String, dynamic>;
    final persistedRegistry =
        persisted['hostRegistry'] as Map<String, dynamic>;
    expect(persistedRegistry[clientDeviceId], isNotNull);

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
  });
}
