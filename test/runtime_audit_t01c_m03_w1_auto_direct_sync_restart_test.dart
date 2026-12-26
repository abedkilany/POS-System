import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart'
    show UnifiedAutoDirectSyncController, UnifiedSyncFactory;
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'automatic Direct failure leaves queue and product durable across reopen',
    (tester) async {
      final directory =
          Directory.systemTemp.createTempSync('m03-auto-direct-restart-');
      addTearDown(() => directory.deleteSync(recursive: true));
      final databaseFile = File('${directory.path}/m03.sqlite');
      var fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          role: DeviceRole.client,
          syncMode: SyncMode.directConnected,
        ),
      ))!;
      final store = fixture.store;
      const productId = 'm03-w1-auto-direct-restart-product';
      await store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          code: 'M03-AUTO-DIRECT-RESTART',
          name: 'Automatic Direct restart preimage',
          price: 19,
          cost: 7,
          stock: 0,
          category: 'M03 automatic Direct restart',
        ),
      );
      final productsBefore = store.catalog.products
          .map((product) => product.toJson())
          .toList(growable: false);
      final queueBefore =
          LocalDatabaseService.getString(SyncSqliteStore.syncQueueKey);
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final paths = <String>[];
      server.listen((request) async {
        paths.add(request.uri.path);
        request.response.statusCode = HttpStatus.internalServerError;
        request.response
            .write('{"error":"injected Direct bootstrap failure"}');
        await request.response.close();
      });
      await DirectSyncSettings(
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
        peerDeviceId: 'm03-w1-auto-direct-restart-host',
        setupComplete: true,
      ).save();

      final controller = UnifiedAutoDirectSyncController(store);
      try {
        await tester.runAsync(controller.start);
      } finally {
        controller.stop();
      }
      await tester.runAsync(() => UnifiedSyncFactory.disposeDirect(store));
      await tester.runAsync(fixture.close);
      fixture = (await tester.runAsync(
        () => M03Fixture.open(
          file: databaseFile,
          role: DeviceRole.client,
          syncMode: SyncMode.directConnected,
        ),
      ))!;
      addTearDown(fixture.close);

      expect(paths, isNotEmpty);
      expect(paths.every((path) => path == '/api/sync/ice-config'), isTrue);
      expect(
        fixture.store.catalog.products
            .map((product) => product.toJson())
            .toList(),
        productsBefore,
      );
      expect(
        LocalDatabaseService.getString(SyncSqliteStore.syncQueueKey),
        queueBefore,
      );
      expect(jsonDecode(queueBefore ?? '[]'), isNotEmpty);
    },
  );
}
