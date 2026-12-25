import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  testWidgets(
    'M03 ACK persistence failure splits automatic sync memory from SQLite queue',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
        ),
      ))!;
      addTearDown(fixture.close);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final pushReceived = Completer<String>();
      final releaseAck = Completer<void>();
      var pullCount = 0;
      server.listen((request) async {
        if (request.method == 'POST' && request.uri.path == '/changes/push') {
          final payload = jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
          final changeId = ((payload['changes'] as List<dynamic>).single
              as Map<String, dynamic>)['id'] as String;
          if (!pushReceived.isCompleted) pushReceived.complete(changeId);
          await releaseAck.future;
          request.response.statusCode = HttpStatus.ok;
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'ackIds': <String>[changeId],
            'rejected': <Object?>[],
          }));
          await request.response.close();
          return;
        }
        if (request.uri.path == '/changes/pull') pullCount++;
        request.response.statusCode = HttpStatus.ok;
        request.response.write(jsonEncode({'changes': <Object>[] }));
        await request.response.close();
      });

      await fixture.store.runtime.updateDeviceName('M03 ACK failure payload');
      await LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: true,
        intervalSeconds: 30,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-auto-sync-ack-failure',
        lastPullCursor: DateTime.utc(2026, 8, 5, 12),
      ).save();
      final controller = UnifiedAutoLanSyncController(fixture.store);
      await controller.start();
      final changeId = await tester.runAsync(
        () => pushReceived.future.timeout(const Duration(seconds: 5)),
      );
      final beforeAck = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[
          const Variable<String>(SyncSqliteStore.syncQueueKey),
        ],
      ).getSingle();
      final beforeRows = jsonDecode(beforeAck.read<String>('value'))
          as List<dynamic>;
      final beforeRow = beforeRows.singleWhere(
        (item) =>
            (item as Map<String, dynamic>)['changeId'] == changeId,
      ) as Map<String, dynamic>;
      expect(beforeRow['status'], 'inProgress');
      await fixture.database.customStatement('''
        CREATE TRIGGER m03_fail_auto_sync_ack_queue
        BEFORE INSERT ON settings
        WHEN NEW.key = '${SyncSqliteStore.syncQueueKey}'
          AND NEW.value LIKE '%"status":"synced"%'
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected ACK queue persistence failure');
        END;
      ''');
      releaseAck.complete();

      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 50; attempt++) {
          final row = fixture.store.sync.queue.singleWhere(
            (item) => item.changeId == changeId,
          );
          if (row.status == 'synced') return;
          await Future<void>.delayed(const Duration(milliseconds: 20));
        }
        throw StateError('The ACK did not update the in-memory queue row.');
      });
      final afterAck = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[
          const Variable<String>(SyncSqliteStore.syncQueueKey),
        ],
      ).getSingle();
      final afterRows = jsonDecode(afterAck.read<String>('value'))
          as List<dynamic>;
      final afterRow = afterRows.singleWhere(
        (item) =>
            (item as Map<String, dynamic>)['changeId'] == changeId,
      ) as Map<String, dynamic>;

      expect(
        fixture.store.sync.queue
            .singleWhere((item) => item.changeId == changeId)
            .status,
        'synced',
      );
      expect(afterRow['status'], 'inProgress');
      expect(pullCount, 0);
      await controller.stop();
    },
  );
}
