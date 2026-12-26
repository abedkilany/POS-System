import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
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
    'repair-specific Direct registry name survives a fresh Host reopen',
    (tester) async {
      final directory = await Directory.systemTemp.createTemp(
        'm03-direct-monitor-repair-restart-',
      );
      addTearDown(() async {
        if (await directory.exists()) await directory.delete(recursive: true);
      });
      final databaseFile = File('${directory.path}/host.sqlite');
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      final hostDeviceId = fixture.store.sync.deviceId;
      const clientDeviceId = 'm03-w1-repair-restart-client';
      const clientName = 'Repaired Direct client after reopen';
      const clientToken = 'm03-w1-repair-restart-token';
      await fixture.store.runtime.updateIdentityDuringSetup(
        fixture.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
        ),
      );
      final lanSettings = LanSyncSettings.load();
      await lanSettings
          .copyWith(pairedDevices: <String, String>{
            ...lanSettings.pairedDevices,
            clientDeviceId: clientToken,
          })
          .save();
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        '{"accountToken":"m03-w1-repair-restart-account","directSyncEnabled":true}',
      );

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final refreshedListObserved = Completer<void>();
      final repairBodies = <Map<String, dynamic>>[];
      var listCalls = 0;
      server.listen((request) async {
        if (request.method == 'GET' &&
            request.uri.path == '/api/sync/devices') {
          listCalls += 1;
          final repairedList = listCalls > 1;
          request.response.headers.contentType = ContentType.json;
          request.response.write(jsonEncode(<String, Object?>{
            'devices': <Object?>[
              <String, Object?>{
                'deviceId': clientDeviceId,
                'deviceName': clientName,
                'platform': 'desktop',
                'role': 'client',
                'transport': 'direct',
                'hostDeviceId': repairedList ? hostDeviceId : '',
                'lastSeenAt': '2037-05-06T07:08:09.000Z',
              },
            ],
          }));
          if (repairedList && !refreshedListObserved.isCompleted) {
            refreshedListObserved.complete();
          }
        } else if (request.method == 'POST' &&
            request.uri.path == '/api/sync/devices/repair-host-links') {
          repairBodies.add(
            jsonDecode(await utf8.decoder.bind(request).join())
                as Map<String, dynamic>,
          );
          request.response.headers.contentType = ContentType.json;
          request.response.write('{"ok":true,"checked":1,"repaired":1}');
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
      await tester.runAsync(
        () => refreshedListObserved.future.timeout(const Duration(seconds: 10)),
      );
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(deadline)) {
          final repaired = LanSyncSettings.load().hostRegistry[clientDeviceId];
          if (repaired?.deviceName == clientName) return;
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
        throw StateError('Repaired Direct registry entry was not persisted.');
      });

      expect(listCalls, 2);
      expect(repairBodies, hasLength(1));
      expect(repairBodies.single['clientDeviceIds'], <String>[clientDeviceId]);
      expect(
        LanSyncSettings.load().hostRegistry[clientDeviceId]?.hostDeviceId,
        hostDeviceId,
      );
      await tester.pumpWidget(m03App(const SizedBox.shrink()));
      await fixture.close();

      final reopened = (await tester.runAsync(
        () => M03Fixture.open(file: databaseFile),
      ))!;
      addTearDown(reopened.close);
      final persisted = LanSyncSettings.load().hostRegistry[clientDeviceId];
      expect(persisted, isNotNull);
      expect(persisted!.hostDeviceId, hostDeviceId);
      expect(persisted.deviceName, clientName);
      expect(persisted.deviceToken, clientToken);
      expect(persisted.source, 'migrated_from_paired_devices');
    },
  );
}
