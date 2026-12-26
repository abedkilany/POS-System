import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M03 VentioApp post-login startup sends one pending LAN change',
    (tester) async {
      final root = Directory.systemTemp.createTempSync('m03-app-start-sync-');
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
      await fixture.store.security.login(
        'owner',
        M03Fixture.ownerPassword,
        remember: true,
      );

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final firstPush = Completer<Map<String, dynamic>>();
      final firstPull = Completer<void>();
      var pushRequests = 0;
      server.listen((request) async {
        if (request.method == 'POST' && request.uri.path == '/changes/push') {
          pushRequests++;
          final payload = jsonDecode(await utf8.decoder.bind(request).join())
              as Map<String, dynamic>;
          if (!firstPush.isCompleted) firstPush.complete(payload);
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
          return;
        }
        if (request.method == 'GET' && request.uri.path == '/changes/pull') {
          request.response.statusCode = HttpStatus.ok;
          request.response.write(jsonEncode({'changes': <Object>[] }));
          await request.response.close();
          if (!firstPull.isCompleted) firstPull.complete();
          return;
        }
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });

      await fixture.store.runtime.updateDeviceName('M03 app startup sync');
      final expectedChanges =
          fixture.store.sync.pendingChangesForTarget('host');
      expect(expectedChanges, isNotEmpty);
      await LanSyncSettings(
        host: '127.0.0.1',
        port: server.port,
        autoSyncEnabled: true,
        intervalSeconds: 30,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-app-startup-sync',
      ).save();

      await tester.pumpWidget(const VentioApp());
      for (var attempt = 0; attempt < 20 && !firstPush.isCompleted; attempt++) {
        await tester.pump(const Duration(milliseconds: 100));
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 10)),
        );
      }
      final payload = await tester.runAsync(() => firstPush.future.timeout(
            const Duration(seconds: 5),
          ));
      await tester.runAsync(() => firstPull.future.timeout(
            const Duration(seconds: 5),
          ));
      final expectedIds = expectedChanges.map((change) => change.id).toSet();
      final sentChanges = payload!['changes'] as List<dynamic>;
      expect(
        sentChanges
            .map((change) =>
                (change as Map<String, dynamic>)['id'] as String)
            .toSet(),
        expectedIds,
      );

      await tester.runAsync(() async {
        for (var attempt = 0; attempt < 50; attempt++) {
          final currentQueue = await fixture.database.customSelect(
            'SELECT value FROM settings WHERE key = ?',
            variables: const <Variable<Object>>[
              Variable<String>(SyncSqliteStore.syncQueueKey),
            ],
          ).getSingle();
          final rows = jsonDecode(currentQueue.read<String>('value'))
              as List<dynamic>;
          final matching = rows
              .map((row) => row as Map<String, dynamic>)
              .where((row) => expectedIds.contains(row['changeId']))
              .toList();
          if (matching.length == expectedIds.length &&
              matching.every((row) => row['status'] == 'synced')) {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      expect(pushRequests, 1);
      final durableQueue = await fixture.database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>(SyncSqliteStore.syncQueueKey),
        ],
      ).getSingle();
      final rows = jsonDecode(durableQueue.read<String>('value'))
          as List<dynamic>;
      final matchingRows = rows
          .map((row) => row as Map<String, dynamic>)
          .where((row) => expectedIds.contains(row['changeId']))
          .toList();
      expect(matchingRows, hasLength(expectedIds.length));
      expect(matchingRows.map((row) => row['status']), everyElement('synced'));

      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
