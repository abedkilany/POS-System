import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/shared/sync_monitoring_section.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'Host monitoring repairs a trusted legacy Direct link and reloads registry',
    (tester) async {
      final fixture = await m03OpenWidgetFixture(tester);
      final store = fixture.store;
      await store.runtime.updateIdentityDuringSetup(
        store.runtime.identity.copyWith(syncMode: SyncMode.directConnected),
      );
      const legacyClientId = 'm03-w1-direct-legacy-client';
      const legacyClientName = 'M03 legacy Direct client';
      final lanSettings = LanSyncSettings.load();
      await lanSettings
          .copyWith(pairedDevices: <String, String>{
            ...lanSettings.pairedDevices,
            legacyClientId: 'm03-w1-local-peer-token',
          })
          .save();
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        jsonEncode(<String, Object?>{
          'accountToken': 'm03-w1-monitoring-token',
          'directSyncEnabled': true,
        }),
      );

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final listReloaded = Completer<void>();
      final repairRequests = <Map<String, dynamic>>[];
      var listCalls = 0;
      server.listen((request) async {
        if (request.method == 'GET' &&
            request.uri.path == '/api/sync/devices') {
          listCalls += 1;
          request.response.headers.contentType = ContentType.json;
          final linked = listCalls > 1;
          request.response.write(jsonEncode(<String, Object?>{
            'devices': <Object?>[
              <String, Object?>{
                'deviceId': legacyClientId,
                'deviceName': legacyClientName,
                'platform': 'desktop',
                'role': 'client',
                'transport': 'direct',
                'hostDeviceId': linked ? store.sync.deviceId : '',
                'lastSeenAt': '2035-01-01T00:00:00.000Z',
              },
            ],
          }));
          if (linked && !listReloaded.isCompleted) listReloaded.complete();
        } else if (request.method == 'POST' &&
            request.uri.path == '/api/sync/devices/repair-host-links') {
          repairRequests.add(
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>,
          );
          request.response.headers.contentType = ContentType.json;
          request.response.write(
            '{"ok":true,"checked":1,"repaired":1}',
          );
        } else {
          request.response.statusCode = HttpStatus.notFound;
        }
        await request.response.close();
      });
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      ).save();

      await tester.pumpWidget(m03App(SyncMonitoringSection(store: store)));
      await tester.runAsync(
        () => listReloaded.future.timeout(const Duration(seconds: 10)),
      );
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(deadline)) {
          if (LanSyncSettings.load()
                  .hostRegistry[legacyClientId]
                  ?.deviceName ==
              legacyClientName) {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        throw StateError('Monitoring did not adopt the refreshed Direct row.');
      });

      expect(listCalls, 2);
      expect(repairRequests, hasLength(1));
      expect(repairRequests.single['storeId'], store.runtime.identity.storeId);
      expect(
        repairRequests.single['branchId'],
        store.runtime.identity.branchId,
      );
      expect(repairRequests.single['hostDeviceId'], store.sync.deviceId);
      expect(
        repairRequests.single['clientDeviceIds'],
        <String>[legacyClientId],
      );
      expect(
        LanSyncSettings.load().hostRegistry[legacyClientId]?.deviceName,
        legacyClientName,
      );
      await fixture.close();
    },
  );
}
