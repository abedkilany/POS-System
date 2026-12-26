import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'M03 failed post-import marker write exposes applied snapshot without reversal',
    () async {
      final host = await M03Fixture.open(
        role: DeviceRole.host,
        syncMode: SyncMode.lanOnly,
      );
      const productId = 'm03-reversal-marker-product';
      await host.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          name: 'Host snapshot product',
          code: 'M03-REVERSAL-MARKER',
          price: 22,
          cost: 10,
          stock: 4,
          category: 'M03 reversal',
        ),
      );
      final snapshot = await host.store.recovery.exportUnifiedSnapshotEnvelope(
        kind: 'full_store',
      );
      final chunks = snapshot['snapshotChunks'] as List<dynamic>;
      final generation =
          (snapshot['hostSnapshotGeneration'] ?? snapshot['snapshotGeneration'])
              ?.toString() ??
          '';
      expect(generation.trim(), isNotEmpty);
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
          code: 'M03-REVERSAL-MARKER',
          price: 11,
          cost: 5,
          stock: 1,
          category: 'M03 reversal',
        ),
      );
      const clientOnlyId = 'm03-reversal-marker-client-only';
      await fixture.store.catalog.addOrUpdateProduct(
        Product(
          id: clientOnlyId,
          name: 'Client-only preimage',
          code: 'M03-REVERSAL-LOCAL',
          price: 8,
          cost: 3,
          stock: 2,
          category: 'M03 local',
        ),
      );

      final initialCursor = DateTime.utc(2026, 8, 5, 12);
      await LanSyncSettings(
        host: '127.0.0.1',
        port: 8787,
        autoSyncEnabled: false,
        hostModeEnabled: false,
        setupComplete: true,
        mode: LanSyncDeviceMode.client,
        secret: 'm03-reversal-marker-secret',
        lastPullCursor: initialCursor,
      ).save();
      final markerKey =
          'applied_host_snapshot_generation_lan_${fixture.store.runtime.identity.storeId}_${fixture.store.runtime.identity.branchId}';
      const triggerName = 'm03_abort_rebuild_applied_marker';
      addTearDown(() async {
        await fixture.database.customStatement(
          'DROP TRIGGER IF EXISTS $triggerName',
        );
        await fixture.close();
      });
      await fixture.database.customStatement('''
        CREATE TRIGGER $triggerName
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = '$markerKey'
        BEGIN
          SELECT RAISE(ABORT, 'M03 injected applied-marker failure');
        END
      ''');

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

      final result = await LanSyncService(fixture.store).repairFromHostSnapshot(
        '127.0.0.1',
        port: server.port,
      );
      await fixture.database.customStatement(
        'DROP TRIGGER IF EXISTS $triggerName',
      );

      expect(result.ok, isFalse);
      expect(result.message, contains('M03 injected applied-marker failure'));
      expect(paths.first, '/snapshot/manifest');
      expect(paths.where((path) => path == '/snapshot/chunk'),
          hasLength(chunks.length));
      expect(paths, isNot(contains('/snapshot/ack')));
      expect(
        fixture.store.catalog.allProductsForDiagnostics
            .singleWhere((product) => product.id == productId)
            .name,
        'Host snapshot product',
      );
      expect(
        fixture.store.catalog.allProductsForDiagnostics
            .any((product) => product.id == clientOnlyId),
        isFalse,
      );
      expect(fixture.store.runtime.identity.deviceRole, DeviceRole.client);
      expect(fixture.store.runtime.identity.deviceId, clientDeviceId);
      expect(LanSyncSettings.load().lastPullCursor, initialCursor);
      final markerRows = await fixture.database.customSelect(
        'SELECT COUNT(*) AS count FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(markerKey)],
      ).getSingle();
      expect(markerRows.read<int>('count'), 0);
    },
  );
}
