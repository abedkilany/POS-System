import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/shared/sync_monitoring_section.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('failed local Direct registry adoption leaves no partial row',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final hostDeviceId = fixture.store.sync.deviceId;
    const clientDeviceId = 'm03-w1-registry-failure-client';
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"m03-w1-registry-failure-token"}',
    );
    await fixture.database.customStatement('''
      CREATE TRIGGER m03_w1_fail_direct_registry_insert
      BEFORE INSERT ON settings
      WHEN NEW.key = 'lan_sync_settings_v1'
      BEGIN SELECT RAISE(ABORT, 'injected Direct registry persistence failure'); END;
    ''');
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
              'deviceName': 'Direct row whose adoption fails',
              'platform': 'windows',
              'role': 'client',
              'transport': 'direct',
              'lastSeenAt': '2036-06-03T12:00:00.000Z',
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

    await tester.pumpWidget(
      m03App(SyncMonitoringSection(store: fixture.store)),
    );
    await tester.pumpAndSettle();

    expect(deviceListRequests, greaterThanOrEqualTo(1));
    expect(LocalDatabaseService.getString(LanSyncSettings.storageKey), isNull);
    expect(LanSyncSettings.load().hostRegistry, isEmpty);
  });
}
