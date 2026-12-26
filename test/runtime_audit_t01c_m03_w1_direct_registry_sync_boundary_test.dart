import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/features/shared/sync_monitoring_section.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Direct registry adoption updates local settings without queuing a sync change',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      const clientDeviceId = 'm03-w1-direct-registry-sync-client';
      final hostDeviceId = fixture.store.sync.deviceId;
      final queueBefore =
          LocalDatabaseService.getString(SyncSqliteStore.syncQueueKey);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      server.listen((request) async {
        if (request.uri.path == '/api/sync/devices') {
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'devices': <Object?>[
              <String, Object?>{
                'deviceId': clientDeviceId,
                'deviceName': 'Direct Registry Sync Boundary',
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

      final registry = LanSyncSettings.load().hostRegistry;
      expect(registry[clientDeviceId]?.hostDeviceId, hostDeviceId);
      expect(
        registry[clientDeviceId]?.deviceName,
        'Direct Registry Sync Boundary',
      );
      expect(
        LocalDatabaseService.getString(SyncSqliteStore.syncQueueKey),
        queueBefore,
      );
    },
  );
}
