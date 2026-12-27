import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'M03 failed Host listener start retries without changing business state',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(role: DeviceRole.host),
      ))!;
      addTearDown(fixture.close);
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: 'm03-w2-host-listener-failure-product',
          code: 'M03-LISTENER-FAILURE',
          name: 'Host listener failure preimage',
          price: 17,
          cost: 8,
          stock: 3,
          category: 'M03 listener failure',
        ),
      );
      final beforeProducts = (await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'products_v4'",
      ).getSingle()).read<String>('value');
      final beforeQueueCount = (await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_queue',
      ).getSingle()).read<int>('row_count');
      final beforeDeviceId = fixture.store.runtime.identity.deviceId;

      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      addTearDown(() => server.close(force: true));
      final firstIceFailure = Completer<void>();
      final listenerRecovered = Completer<void>();
      var iceAttempts = 0;
      var signalingConnections = 0;
      server.listen((request) async {
        if (request.uri.path == '/api/sync/ice-config') {
          iceAttempts += 1;
          request.response.statusCode = iceAttempts == 1
              ? HttpStatus.internalServerError
              : HttpStatus.notFound;
          await request.response.close();
          if (iceAttempts == 1 && !firstIceFailure.isCompleted) {
            firstIceFailure.complete();
          }
          return;
        }
        if (request.uri.path == '/api/sync/realtime') {
          final socket = await WebSocketTransformer.upgrade(request);
          signalingConnections += 1;
          if (!listenerRecovered.isCompleted) listenerRecovered.complete();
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

      final result = await tester.runAsync(() => adapter.syncNow());
      await tester.runAsync(
        () => firstIceFailure.future.timeout(const Duration(seconds: 5)),
      );
      expect(result?.ok, isTrue);
      await tester.runAsync(
        () => listenerRecovered.future.timeout(const Duration(seconds: 6)),
      );
      expect(iceAttempts, 2);
      expect(signalingConnections, 1);

      final afterProducts = (await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key = 'products_v4'",
      ).getSingle()).read<String>('value');
      final afterQueueCount = (await fixture.database.customSelect(
        'SELECT COUNT(*) AS row_count FROM sync_queue',
      ).getSingle()).read<int>('row_count');
      expect(afterProducts, beforeProducts);
      expect(afterQueueCount, beforeQueueCount);
      expect(fixture.store.runtime.identity.deviceId, beforeDeviceId);
      expect(fixture.store.runtime.identity.isHost, isTrue);

      await tester.runAsync(adapter.stopHostIfSupported);
    },
  );
}
