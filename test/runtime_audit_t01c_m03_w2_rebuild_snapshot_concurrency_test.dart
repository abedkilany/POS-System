import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-006 concurrent Host snapshot rebuilds converge on one Client state',
      () async {
    final host = await M03Fixture.open(
      role: DeviceRole.host,
      syncMode: SyncMode.lanOnly,
    );
    const productId = 'm03-rebuild-concurrency-product';
    await host.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: 'Authoritative Host product',
        code: 'M03-REBUILD-CONCURRENT',
        price: 22,
        cost: 10,
        stock: 4,
        category: 'M03',
      ),
    );
    final snapshot = await host.store.recovery.exportUnifiedSnapshotEnvelope(
      kind: 'full_store',
    );
    final chunks = snapshot['snapshotChunks'] as List<dynamic>;
    await host.close();

    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.lanOnly,
    );
    addTearDown(fixture.close);
    final clientDeviceId = fixture.store.runtime.identity.deviceId;
    const staleProductId = 'm03-rebuild-concurrency-client-only';
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: productId,
        name: 'Stale Client product',
        code: 'M03-REBUILD-CONCURRENT',
        price: 10,
        cost: 4,
        stock: 1,
        category: 'M03',
      ),
    );
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: staleProductId,
        name: 'Client-only preimage',
        code: 'M03-CLIENT-ONLY',
        price: 8,
        cost: 3,
        stock: 2,
        category: 'M03 local',
      ),
    );
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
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
        final ordinal = int.parse(request.uri.queryParameters['ordinal']!);
        request.response.write(jsonEncode(<String, Object?>{
          'chunk': chunks[ordinal],
          'ordinal': ordinal,
          'totalChunks': chunks.length,
        }));
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final service = LanSyncService(fixture.store);
    final results = await Future.wait(<Future<LanSyncResult>>[
      service.repairFromHostSnapshot('127.0.0.1', port: server.port),
      service.repairFromHostSnapshot('127.0.0.1', port: server.port),
    ]);

    expect(results.map((result) => result.ok), <bool>[true, true]);
    expect(paths.where((path) => path == '/snapshot/manifest'), hasLength(2));
    expect(
      paths.where((path) => path == '/snapshot/chunk'),
      hasLength(chunks.length * 2),
    );
    expect(
      fixture.store.catalog.allProductsForDiagnostics
          .singleWhere((product) => product.id == productId)
          .name,
      'Authoritative Host product',
    );
    expect(
      fixture.store.catalog.allProductsForDiagnostics
          .any((product) => product.id == staleProductId),
      isFalse,
    );
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
    expect(fixture.store.runtime.identity.deviceId, clientDeviceId);
    final durableProduct = await fixture.database.customSelect(
      'SELECT name FROM products WHERE id = ?',
      variables: <Variable<Object>>[Variable.withString(productId)],
    ).getSingle();
    expect(durableProduct.read<String>('name'), 'Authoritative Host product');
    final staleDurableRows = await fixture.database.customSelect(
      'SELECT COUNT(*) AS count FROM products WHERE id = ?',
      variables: const <Variable<Object>>[
        Variable.withString(staleProductId),
      ],
    ).getSingle();
    expect(staleDurableRows.read<int>('count'), 0);
  });
}
