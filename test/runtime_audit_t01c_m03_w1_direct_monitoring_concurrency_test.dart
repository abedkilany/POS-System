import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/shared/sync_monitoring_section.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets('overlapping monitoring refreshes keep one registry entry',
      (tester) async {
    final fixture = await m03OpenWidgetFixture(tester);
    final hostDeviceId = fixture.store.sync.deviceId;
    const clientDeviceId = 'm03-w1-monitoring-concurrent-client';
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"m03-w1-monitoring-concurrency-token"}',
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final bothRequestsEntered = Completer<void>();
    final releaseResponses = Completer<void>();
    var requestCount = 0;
    server.listen((request) async {
      if (request.uri.path == '/api/sync/devices') {
        requestCount += 1;
        if (requestCount == 2 && !bothRequestsEntered.isCompleted) {
          bothRequestsEntered.complete();
        }
        await releaseResponses.future;
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'devices': <Object?>[
            <String, Object?>{
              'deviceId': clientDeviceId,
              'deviceName': 'Concurrent Direct client',
              'platform': 'windows',
              'role': 'client',
              'transport': 'direct',
              'lastSeenAt': '2036-06-04T12:00:00.000Z',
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
    await tester.pump();
    final tr = AppLocalizations.of(
      tester.element(find.byType(SyncMonitoringSection)),
    );
    await tester.tap(find.text(tr.text('sync_monitoring_diagnostics')));
    await tester.pump();
    await tester.tap(
      find.widgetWithText(OutlinedButton, tr.text('refresh')),
    );
    await tester.pump();
    await tester.runAsync(() => bothRequestsEntered.future);
    releaseResponses.complete();
    await tester.runAsync(
      () => Future<void>.delayed(const Duration(milliseconds: 20)),
    );
    await tester.pumpAndSettle();

    expect(requestCount, 2);
    expect(
      LanSyncSettings.load().hostRegistry.keys.where(
        (deviceId) => deviceId == clientDeviceId,
      ),
      hasLength(1),
    );
    expect(
      LanSyncSettings.load().hostRegistry[clientDeviceId]?.deviceName,
      'Concurrent Direct client',
    );
  });
}
