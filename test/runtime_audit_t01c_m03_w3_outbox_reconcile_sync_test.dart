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
    'M03 Client outbox reconciliation sends the restored change and persists its ACK',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      ))!;
      addTearDown(fixture.close);

      await fixture.store.runtime.updateDeviceName(
        'M03 reconciled outbox payload',
      );
      final changeId = fixture.store.sync.pendingChanges.single.id;
      await LocalDatabaseService.setString(SyncSqliteStore.syncQueueKey, '[]');
      await fixture.store.runtime.reloadAllAfterDatabaseChange();

      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingChanges.single.id, changeId);
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      expect(fixture.store.sync.pendingQueue.single.changeId, changeId);
      final repairedQueue = await fixture.database.customSelect(
        'SELECT change_id, target, status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(repairedQueue.read<String>('change_id'), changeId);
      expect(repairedQueue.read<String>('target'), 'host');
      expect(repairedQueue.read<String>('status'), 'pending');

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final pushed = Completer<Map<String, dynamic>>();
      final pulled = Completer<void>();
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
          if (!pushed.isCompleted) pushed.complete(payload);
          return;
        }
        if (request.method == 'GET' && request.uri.path == '/changes/pull') {
          request.response.statusCode = HttpStatus.ok;
          request.response.write(jsonEncode({'changes': <Object>[] }));
          await request.response.close();
          if (!pulled.isCompleted) pulled.complete();
          return;
        }
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });

      await LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: true,
        intervalSeconds: 30,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-reconcile-sync-boundary',
      ).save();
      final controller = UnifiedAutoLanSyncController(fixture.store);
      addTearDown(controller.stop);
      await controller.start();
      final payload = await tester.runAsync(() async {
        final result = await pushed.future.timeout(const Duration(seconds: 5));
        await pulled.future.timeout(const Duration(seconds: 5));
        return result;
      });

      final changes = payload!['changes'] as List<dynamic>;
      final sent = changes
          .map((change) => change as Map<String, dynamic>)
          .singleWhere((change) => change['id'] == changeId);
      expect(paths, <String>['/changes/push', '/changes/pull']);
      expect(sent['entityType'], 'app_identity');
      expect(
        (sent['payload'] as Map<String, dynamic>)['deviceName'],
        'M03 reconciled outbox payload',
      );
      expect(
        await LocalDatabaseService.pendingSyncQueueCountForTarget(
          'host',
          readyOnly: false,
        ),
        0,
      );
      final acknowledged = await fixture.database.customSelect(
        'SELECT change_id, status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(acknowledged.read<String>('change_id'), changeId);
      expect(acknowledged.read<String>('status'), 'synced');
    },
  );
}
