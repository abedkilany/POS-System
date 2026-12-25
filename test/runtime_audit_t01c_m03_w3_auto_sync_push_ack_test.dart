import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 automatic LAN sync pushes a pending identity change and receives its ACK',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('m03-auto-sync-restart-');
      addTearDown(() => root.deleteSync(recursive: true));
      final databaseFile = File('${root.path}${Platform.pathSeparator}store.sqlite');
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      ))!;
      addTearDown(fixture.close);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final pushPayloadReceived = Completer<Map<String, dynamic>>();
      final pullReceived = Completer<void>();
      final paths = <String>[];
      server.listen((request) async {
        paths.add(request.uri.path);
        if (request.method == 'POST' && request.uri.path == '/changes/push') {
          final payload = jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
          final changes = payload['changes'] as List<dynamic>;
          request.response.statusCode = HttpStatus.ok;
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'ackIds': changes
                .map((change) => (change as Map<String, dynamic>)['id'])
                .toList(),
            'rejected': <Object?>[],
          }));
          await request.response.close();
          if (!pushPayloadReceived.isCompleted) {
            pushPayloadReceived.complete(payload);
          }
          return;
        }
        if (request.method == 'GET' && request.uri.path == '/changes/pull') {
          request.response.statusCode = HttpStatus.ok;
          request.response.write(jsonEncode({'changes': <Object>[] }));
          await request.response.close();
          if (!pullReceived.isCompleted) pullReceived.complete();
          return;
        }
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });

      await fixture.store.runtime.updateDeviceName('M03 automatic sync payload');
      final persistedIdentityEvents = await fixture.database.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'app_identity' ORDER BY sequence",
      ).get();
      expect(persistedIdentityEvents, isNotEmpty);
      expect(
        persistedIdentityEvents.last.read<String>('payload_json'),
        contains('M03 automatic sync payload'),
      );
      final expectedChanges = fixture.store.sync.pendingChangesForTarget('host');
      expect(expectedChanges, isNotEmpty);
      await LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: true,
        intervalSeconds: 30,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-auto-sync-push-ack',
        lastPullCursor: DateTime.utc(2026, 8, 5, 12),
      ).save();
      final controller = UnifiedAutoLanSyncController(fixture.store);
      await controller.start();
      final payload = await tester.runAsync(() async {
        final push = await pushPayloadReceived.future.timeout(
          const Duration(seconds: 5),
        );
        await pullReceived.future.timeout(const Duration(seconds: 5));
        return push;
      });

      expect(paths, <String>['/changes/push', '/changes/pull']);
      final changes = payload!['changes'] as List<dynamic>;
      final sentIds = changes
          .map((change) => (change as Map<String, dynamic>)['id'] as String)
          .toSet();
      expect(sentIds, expectedChanges.map((change) => change.id).toSet());
      expect(
        changes.map((change) => change as Map<String, dynamic>).any(
              (change) =>
                  change['entityType'] == 'app_identity' &&
                  (change['payload'] as Map<String, dynamic>)['deviceName'] ==
                      'M03 automatic sync payload',
            ),
        isTrue,
      );
      expect(
        await LocalDatabaseService.pendingSyncQueueCountForTarget(
          'host',
          readyOnly: false,
        ),
        0,
      );
      await controller.stop();
      await fixture.close();

      final reopened = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      ))!;
      final durableQueue = await reopened.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[
          const Variable<String>(SyncSqliteStore.syncQueueKey),
        ],
      ).getSingle();
      final durableRows = jsonDecode(durableQueue.read<String>('value'))
          as List<dynamic>;
      final expectedIds = expectedChanges.map((change) => change.id).toSet();
      final durableChanges = durableRows
          .map((row) => row as Map<String, dynamic>)
          .where((row) => expectedIds.contains(row['changeId']))
          .toList();
      expect(durableChanges, hasLength(expectedIds.length));
      expect(durableChanges.map((row) => row['status']),
          everyElement('synced'));
      expect(reopened.store.runtime.identity.deviceName,
          'M03 automatic sync payload');
    },
  );
}
