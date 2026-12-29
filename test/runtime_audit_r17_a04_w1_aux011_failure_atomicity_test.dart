import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'R17-A04-W1-02 AUX-011.failure_atomicity keeps ACK failure consistent across memory and SQLite',
    () async {
      final fixture = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.lanOnly,
      );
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
        if (request.method == 'GET' && request.uri.path == '/changes/pull') {
          pullCount++;
        }
        request.response.statusCode = HttpStatus.ok;
        request.response.write(jsonEncode(<String, Object?>{
          'changes': <Object>[],
        }));
        await request.response.close();
      });

      await fixture.store.runtime.updateDeviceName('R17 ACK failure payload');
      await LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: true,
        intervalSeconds: 30,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'r17-a04-w1-02-ack-failure',
      ).save();

      final controller = UnifiedAutoLanSyncController(fixture.store);
      final sync = controller.runClientSync();
      final changeId = await pushReceived.future.timeout(
        const Duration(seconds: 5),
      );
      final beforeAck = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      expect(beforeAck.read<String>('status'), 'inProgress');

      await fixture.database.customStatement('''
        CREATE TRIGGER r17_fail_auto_sync_ack_queue
        BEFORE INSERT ON sync_queue
        WHEN NEW.status = 'synced'
        BEGIN
          SELECT RAISE(ABORT, 'R17 injected ACK queue persistence failure');
        END;
      ''');
      releaseAck.complete();
      await sync.timeout(const Duration(seconds: 5));

      final queueRows = await fixture.database.customSelect(
        'SELECT status FROM sync_queue WHERE change_id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).get();
      final eventRows = await fixture.database.customSelect(
        'SELECT is_synced FROM sync_events WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(changeId)],
      ).getSingle();
      final memoryQueueStatus = fixture.store.sync.queue
          .singleWhere((item) => item.changeId == changeId)
          .status;

      expect(queueRows.single.read<String>('status'), 'failed');
      expect(memoryQueueStatus, 'failed');
      expect(eventRows.read<int>('is_synced'), 0);
      expect(pullCount, 0);
    },
  );
}
