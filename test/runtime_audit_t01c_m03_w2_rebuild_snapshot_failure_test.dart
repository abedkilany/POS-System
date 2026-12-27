import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-006 failed Host snapshot chunk leaves the Client preimage intact',
      () async {
    final host = await M03Fixture.open(
      role: DeviceRole.host,
      syncMode: SyncMode.lanOnly,
    );
    const productId = 'm03-rebuild-failure-host-product';
    await host.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: 'Incoming Host product',
        code: 'M03-REBUILD-FAILURE',
        price: 22,
        cost: 10,
        stock: 4,
        category: 'M03',
      ),
    );
    final snapshot = await host.store.recovery.exportUnifiedSnapshotEnvelope(
      kind: 'full_store',
    );
    await host.close();

    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    final clientDeviceId = fixture.store.runtime.identity.deviceId;
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: 'Client preimage product',
        code: 'M03-REBUILD-FAILURE',
        price: 11,
        cost: 5,
        stock: 1,
        category: 'M03',
      ),
    );
    final initialCursor = DateTime.utc(2026, 8, 5, 12);
    await LanSyncSettings(
      host: '127.0.0.1',
      port: 0,
      autoSyncEnabled: false,
      hostModeEnabled: false,
      setupComplete: true,
      mode: LanSyncDeviceMode.client,
      secret: 'm03-rebuild-failure-token',
      lastPullCursor: initialCursor,
    ).save();
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final chunkRequested = Completer<void>();
    final paths = <String>[];
    server.listen((request) async {
      paths.add(request.uri.path);
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path == '/snapshot/manifest') {
        request.response.write(jsonEncode(<String, Object?>{
          'snapshotManifest': snapshot['snapshotManifest'],
          'totalChunks': snapshot['totalChunks'],
          'snapshotFormat': snapshot['snapshotFormat'],
          'snapshotVersion': snapshot['snapshotVersion'],
          'snapshotKind': snapshot['snapshotKind'],
          'syncGeneratedAt': snapshot['syncGeneratedAt'],
          'syncGeneratedSequence': snapshot['syncGeneratedSequence'],
          'snapshotGeneration': snapshot['snapshotGeneration'],
          'hostSnapshotGeneration': snapshot['hostSnapshotGeneration'],
          'restoreCommandId': snapshot['restoreCommandId'],
          'hostRestoreCommandId': snapshot['hostRestoreCommandId'],
        }));
      } else if (request.uri.path == '/snapshot/chunk') {
        request.response.statusCode = HttpStatus.serviceUnavailable;
        request.response.write('{"error":"injected snapshot chunk failure"}');
        if (!chunkRequested.isCompleted) chunkRequested.complete();
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final result = await LanSyncService(fixture.store).repairFromHostSnapshot(
      '127.0.0.1',
      port: server.port,
      token: 'm03-rebuild-failure-token',
    );
    await chunkRequested.future.timeout(const Duration(seconds: 5));

    expect(result.ok, isFalse);
    expect(paths, <String>['/snapshot/manifest', '/snapshot/chunk']);
    expect(
      fixture.store.catalog.allProductsForDiagnostics
          .singleWhere((product) => product.id == productId)
          .name,
      'Client preimage product',
    );
    final persistedProducts = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'products_v4'",
    ).getSingle();
    final productRows = jsonDecode(persistedProducts.read<String>('value'))
        as List<dynamic>;
    final persistedProduct = productRows.singleWhere(
      (row) => (row as Map<String, dynamic>)['id'] == productId,
    ) as Map<String, dynamic>;
    expect(persistedProduct['name'], 'Client preimage product');
    expect(persistedProduct['stock'], 1);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
    expect(fixture.store.runtime.identity.deviceId, clientDeviceId);
    expect(LanSyncSettings.load().lastPullCursor, initialCursor);
  });
}
