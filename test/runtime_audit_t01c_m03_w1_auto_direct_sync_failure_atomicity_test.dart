import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/sync_unified/unified_auto_sync_controller.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'automatic Direct sync keeps its local queue preimage when ICE setup fails',
    (tester) async {
      final fixture = await tester.runAsync(
        () => M03Fixture.open(
          role: DeviceRole.client,
          syncMode: SyncMode.directConnected,
        ),
      );
      final store = fixture!.store;
      const productId = 'm03-w1-auto-direct-failure-product';
      await store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          code: 'M03-AUTO-DIRECT-FAILURE',
          name: 'Automatic Direct failure preimage',
          price: 17,
          cost: 6,
          stock: 0,
          category: 'M03 automatic Direct failure',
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
        request.response.write('{"error":"injected ICE setup failure"}');
        await request.response.close();
      });
      await DirectSyncSettings(
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
        peerDeviceId: 'm03-w1-auto-direct-host',
        setupComplete: true,
      ).save();

      final controller = UnifiedAutoDirectSyncController(store);
      try {
        await tester.runAsync(controller.start);
      } finally {
        controller.stop();
      }

      expect(paths, isNotEmpty);
      expect(paths.every((path) => path == '/api/sync/ice-config'), isTrue);
      expect(store.catalog.products.map((product) => product.toJson()).toList(),
          productsBefore);
      expect(
        LocalDatabaseService.getString(SyncSqliteStore.syncQueueKey),
        queueBefore,
      );
      expect(jsonDecode(queueBefore ?? '[]'), isNotEmpty);
    },
  );
}
