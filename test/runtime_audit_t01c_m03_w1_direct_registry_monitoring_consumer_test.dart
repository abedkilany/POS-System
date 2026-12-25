import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/features/shared/sync_monitoring_section.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('Direct device appears through the shared Host Registry consumer',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    const clientDeviceId = 'm03-w1-direct-cross-module-client';
    final hostDeviceId = fixture.store.sync.deviceId;
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"m03-w1-direct-cross-module-token"}',
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/api/sync/devices') {
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'devices': <Object?>[
            <String, Object?>{
              'deviceId': clientDeviceId,
              'deviceName': 'Direct Registry Cross Module',
              'platform': 'windows',
              'role': 'client',
              'transport': 'direct',
              'lastSeenAt': '2036-07-01T12:00:00.000Z',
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
    final apiUrl = 'http://127.0.0.1:${server.port}';
    await VpsControlPlaneSettings(enabled: true, apiBaseUrl: apiUrl).save();
    await DirectSyncSettings(
      apiBaseUrl: apiUrl,
      peerDeviceId: '',
      setupComplete: false,
    ).save();
    m03UseWideView(tester);

    await tester.pumpWidget(
      m03App(SyncMonitoringSection(store: fixture.store)),
    );
    await tester.pumpAndSettle();

    expect(find.text('Direct Registry Cross Module'), findsWidgets);
    expect(
      LanSyncSettings.load().hostRegistry[clientDeviceId]?.hostDeviceId,
      hostDeviceId,
    );
    expect(
      LanSyncSettings.load().hostRegistry[clientDeviceId]?.deviceName,
      'Direct Registry Cross Module',
    );
  });
}
