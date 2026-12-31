import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M03 automatic Direct listener restart leaves pending Host outbox unchanged',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.host,
          syncMode: SyncMode.directConnected,
        ),
      ))!;
      addTearDown(fixture.close);

      await fixture.store.sync.updateAppIdentityLocalOnly(
        fixture.store.runtime.identity.copyWith(activeSyncTransport: 'direct'),
      );
      await fixture.store.runtime.updateDeviceName(
        'M03 listener cross-module pending work',
      );
      expect(fixture.store.sync.pendingChanges, hasLength(1));
      expect(fixture.store.sync.pendingQueue, hasLength(1));
      final changeIdsBefore =
          fixture.store.sync.pendingChanges.map((item) => item.id).toList();
      final queueBefore = fixture.store.sync.pendingQueue
          .map((item) => jsonEncode(item.toJson()))
          .toList();
      final durableChangesBefore = await LocalDatabaseService.getString(
        SyncSqliteStore.syncChangesKey,
      );
      final durableQueueBefore = await LocalDatabaseService.getString(
        SyncSqliteStore.syncQueueKey,
      );

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final firstListener = Completer<void>();
      final restartedListener = Completer<void>();
      final signalingSockets = <WebSocket>[];
      final requestPaths = <String>[];
      server.listen((request) async {
        requestPaths.add(request.uri.path);
        if (request.uri.path == '/api/sync/ice-config') {
          request.response.statusCode = HttpStatus.notFound;
          await request.response.close();
          return;
        }
        if (request.uri.path == '/api/sync/realtime') {
          final socket = await WebSocketTransformer.upgrade(request);
          signalingSockets.add(socket);
          if (signalingSockets.length == 1 && !firstListener.isCompleted) {
            firstListener.complete();
          }
          if (signalingSockets.length == 2 && !restartedListener.isCompleted) {
            restartedListener.complete();
          }
          socket.listen((_) {}, onDone: () {});
          return;
        }
        request.response.statusCode = HttpStatus.notFound;
        await request.response.close();
      });

      final adapter = DirectSyncTransportAdapter(
        fixture.store,
        settings: DirectSyncSettings(
          apiBaseUrl: 'http://127.0.0.1:${server.port}',
          peerDeviceId: '',
        ),
      );
      addTearDown(adapter.stopHostIfSupported);
      final startResult = await tester.runAsync(() => adapter.syncNow());
      expect(startResult?.ok, isTrue);
      await tester.runAsync(
        () => firstListener.future.timeout(const Duration(seconds: 5)),
      );
      expect(signalingSockets, hasLength(1));

      await tester.runAsync(() => signalingSockets.first.close());
      await tester.runAsync(
        () => restartedListener.future.timeout(const Duration(seconds: 6)),
      );

      expect(requestPaths, <String>[
        '/api/sync/ice-config',
        '/api/sync/realtime',
        '/api/sync/ice-config',
        '/api/sync/realtime',
      ]);
      expect(fixture.store.sync.pendingChanges.map((item) => item.id).toList(),
          changeIdsBefore);
      expect(
        fixture.store.sync.pendingQueue
            .map((item) => jsonEncode(item.toJson()))
            .toList(),
        queueBefore,
      );
      expect(
        await LocalDatabaseService.getString(SyncSqliteStore.syncChangesKey),
        durableChangesBefore,
      );
      expect(
        await LocalDatabaseService.getString(SyncSqliteStore.syncQueueKey),
        durableQueueBefore,
      );
      await tester.runAsync(adapter.stopHostIfSupported);
    },
  );
}
