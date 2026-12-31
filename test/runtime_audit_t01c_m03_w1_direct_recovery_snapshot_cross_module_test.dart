import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Direct recovery applies the claimed Store snapshot across domains',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-direct-recovery-product',
        code: 'M03-DIRECT-RECOVERY',
        name: 'Product in Direct recovery snapshot',
        price: 23,
        cost: 9,
        stock: 6,
        category: 'M03 Direct recovery',
      ),
    );
    final snapshot = await fixture.store.recovery.exportUnifiedSnapshotEnvelope(
      kind: 'full_store',
    );
    final chunks = snapshot['snapshotChunks'] as List<dynamic>;
    await LocalDatabaseService.setString(
      'account_auth_cache_v1',
      '{"accountToken":"m03-w1-direct-recovery-account-token"}',
    );
    await fixture.store.catalog.addOrUpdateProduct(
      Product(
        id: 'm03-w1-direct-recovery-product',
        code: 'M03-DIRECT-RECOVERY',
        name: 'Locally diverged product',
        price: 1,
        cost: 1,
        stock: 0,
        category: 'M03 Direct recovery',
      ),
    );

    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      if (request.uri.path == '/api/sync/realtime') {
        final socket = await WebSocketTransformer.upgrade(request);
        socket.listen((raw) {
          final packet = jsonDecode(raw.toString()) as Map<String, dynamic>;
          if (packet['type'] != 'relay_request') return;
          final requestId = packet['requestId']?.toString() ?? '';
          final requestKind = packet['requestKind']?.toString() ?? '';
          if (requestId.isEmpty) return;
          final response = <String, Object?>{
            'type': 'relay_response',
            'requestId': requestId,
            'ok': true,
          };
          if (requestKind == 'direct_snapshot_manifest') {
            response.addAll(<String, Object?>{
              'jobId': 'm03-w1-direct-recovery-job',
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
            });
          } else if (requestKind == 'direct_snapshot_chunk') {
            final ordinal = (packet['ordinal'] as num).toInt();
            response.addAll(<String, Object?>{
              'chunk': chunks[ordinal],
              'ordinal': ordinal,
              'totalChunks': chunks.length,
            });
          }
          socket.add(jsonEncode(response));
        });
        return;
      }
      if (request.uri.path == '/api/sync/recovery/claim') {
        await utf8.decoder.bind(request).join();
        request.response.headers.contentType = ContentType.json;
        request.response.write(jsonEncode(<String, Object?>{
          'ok': true,
          'storeId': fixture.store.runtime.identity.storeId,
          'branchId': fixture.store.runtime.identity.branchId,
          'hostDeviceId': 'm03-w1-direct-recovery-host',
          'deviceToken': 'm03-w1-direct-recovery-token',
          'snapshotGeneration': snapshot['snapshotGeneration'],
          'restoreCommandId': snapshot['restoreCommandId'],
        }));
      } else if (request.uri.path == '/api/sync/realtime-ticket') {
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"ticket":"m03-w1-recovery-ticket"}');
      } else if (request.uri.path == '/api/sync/host-heartbeat') {
        await utf8.decoder.bind(request).join();
        request.response.headers.contentType = ContentType.json;
        request.response.write('{"ok":true}');
      } else {
        request.response.statusCode = HttpStatus.notFound;
      }
      await request.response.close();
    });

    final result = await DirectControlPlaneService(fixture.store)
        .recoverExistingStoreFromDirect(
      VpsControlPlaneSettings(
        enabled: false,
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      ),
      storeId: fixture.store.runtime.identity.storeId,
      branchId: fixture.store.runtime.identity.branchId,
    );

    expect(result.ok, isTrue);
    expect(result.restoredSnapshot, isTrue);
    expect(fixture.store.runtime.identity.deviceRole, DeviceRole.host);
    expect(fixture.store.runtime.identity.syncMode, SyncMode.localOnly);
    expect(fixture.store.runtime.identity.deviceToken,
        'm03-w1-direct-recovery-token');
    final restored = fixture.store.catalog.products.singleWhere(
      (product) => product.id == 'm03-w1-direct-recovery-product',
    );
    expect(restored.name, 'Product in Direct recovery snapshot');
    expect(restored.price, 23);
    final persisted = await fixture.database.customSelect(
      "SELECT value FROM settings WHERE key = 'products_v4'",
    ).getSingle();
    final rows = jsonDecode(persisted.read<String>('value')) as List<dynamic>;
    final durable = rows.singleWhere(
      (row) => row['id'] == 'm03-w1-direct-recovery-product',
    );
    expect(durable['name'], 'Product in Direct recovery snapshot');
  });
}
