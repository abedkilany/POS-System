import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/shared/sync_monitoring_section.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
      'view-only Host monitoring still performs automatic registry adoption',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    const clientDeviceId = 'm03-w1-view-only-monitoring-client';
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"m03-w1-view-only-monitoring-token"}',
    );
    await fixture.store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm03-w1-view-only-monitor-actor',
        fullName: 'M03 view-only monitor actor',
        username: 'm03-view-only-monitor-actor',
        passwordHash: '',
        roleId: 'm03-w1-view-only-monitor-actor',
      ),
      currentRole: 'm03-w1-view-only-monitor-actor',
      permissions: const <String>{AppPermission.syncView},
      rememberLogin: false,
    );
    expect(fixture.store.security.hasPermission(AppPermission.syncManage),
        isFalse);
    final hostDeviceId = fixture.store.sync.deviceId;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    var requestCount = 0;
    server.listen((request) async {
      if (request.uri.path == '/api/sync/devices') {
        requestCount += 1;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'devices': <Object?>[
            <String, Object?>{
              'deviceId': clientDeviceId,
              'deviceName': 'View-only linked client',
              'platform': 'windows',
              'role': 'client',
              'transport': 'direct',
              'lastSeenAt': '2036-06-02T12:00:00.000Z',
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
    m03UseWideView(tester);

    await tester.pumpWidget(
      m03App(SyncMonitoringSection(store: fixture.store)),
    );
    await tester.pumpAndSettle();

    expect(requestCount, greaterThanOrEqualTo(1));
    expect(
      LanSyncSettings.load().hostRegistry[clientDeviceId]?.deviceName,
      'View-only linked client',
    );
  });
}
