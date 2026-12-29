import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/sync_diagnostics_log.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

Future<Map<String, Object?>> _durableHostState(M03Fixture fixture) async {
  final products = await fixture.database.customSelect(
    "SELECT value FROM settings WHERE key = 'products_v4'",
  ).getSingle();
  final identity = await fixture.database.customSelect(
    "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
  ).getSingle();
  final syncTables = <String, List<Map<String, dynamic>>>{};
  for (final table in [
    'sync_events',
    'pending_sync_changes',
    'sync_queue',
  ]) {
    syncTables[table] = (await fixture.database.customSelect(
      'SELECT * FROM $table ORDER BY id',
    ).get()).map((row) => row.data).toList(growable: false);
  }
  return <String, Object?>{
    'products': products.read<String>('value'),
    'identity': identity.read<String>('value'),
    'sync': syncTables,
    'deviceId': fixture.store.runtime.identity.deviceId,
    'deviceRole': fixture.store.runtime.identity.deviceRole.name,
    'isHost': fixture.store.runtime.identity.isHost,
  };
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'R17-A04-W3-03 AUX-067 Direct listener retry preserves Host state across the failed start',
    (tester) async {
      final fixture = (await tester.runAsync(
        () => M03Fixture.open(role: DeviceRole.host),
      ))!;
      addTearDown(fixture.close);
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: 'r17-w3-aux067-host-product',
          code: 'R17-AUX067',
          name: 'Host listener retry preimage',
          price: 17,
          cost: 8,
          stock: 3,
          category: 'R17 listener retry',
        ),
      );
      final before = await _durableHostState(fixture);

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

      SyncDiagnosticsLog.clear();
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
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 2));
        while (!SyncDiagnosticsLog.dump().contains('host listener retry=') &&
            DateTime.now().isBefore(deadline)) {
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });
      expect(SyncDiagnosticsLog.dump(), contains('host listener retry='));
      final afterFirstFailure = await tester.runAsync(
        () => _durableHostState(fixture),
      );
      expect(afterFirstFailure, equals(before));
      expect(iceAttempts, 1);

      await tester.runAsync(
        () => listenerRecovered.future.timeout(const Duration(seconds: 6)),
      );
      expect(iceAttempts, 2);
      expect(signalingConnections, 1);
      final afterRecovery = await tester.runAsync(
        () => _durableHostState(fixture),
      );
      expect(afterRecovery, equals(before));
      expect(fixture.store.runtime.identity.isHost, isTrue);

      await tester.runAsync(adapter.stopHostIfSupported);
    },
  );
}
