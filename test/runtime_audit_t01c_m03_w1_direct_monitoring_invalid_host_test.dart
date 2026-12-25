import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/shared/sync_monitoring_section.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('monitoring does not adopt a Direct row linked to another Host',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    const foreignClientId = 'm03-w1-foreign-host-client';
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"m03-w1-invalid-host-monitor-token"}',
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var listRequests = 0;
    server.listen((request) async {
      if (request.uri.path == '/api/sync/devices') {
        listRequests += 1;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'devices': <Object?>[
            <String, Object?>{
              'deviceId': foreignClientId,
              'deviceName': 'Foreign Host client',
              'platform': 'windows',
              'role': 'client',
              'transport': 'direct',
              'lastSeenAt': '2036-06-05T12:00:00.000Z',
              'hostDeviceId': 'm03-unrelated-host',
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
    m03UseWideView(tester);

    await tester.pumpWidget(
      m03App(SyncMonitoringSection(store: fixture.store)),
    );
    await tester.pumpAndSettle();

    expect(listRequests, greaterThanOrEqualTo(1));
    expect(LanSyncSettings.load().hostRegistry, isEmpty);
    expect(
      LocalDatabaseService.getString(LanSyncSettings.storageKey),
      isNull,
    );
  });
}
