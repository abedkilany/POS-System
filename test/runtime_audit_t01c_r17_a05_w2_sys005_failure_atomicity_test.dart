import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/models/product.dart';

void main() {
  test(
    'AUD-T01C-R17-A05-W2-SYS005-FA-01 failed recovery identity commit preserves runtime and durable identity',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys005-',
      );
      final db = VentioDriftDatabase(
        NativeDatabase(
          File('${directory.path}${Platform.pathSeparator}recovery.sqlite'),
        ),
      );
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);

      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-OLD',
        branchId: 'BR-R17-A05-OLD',
        deviceId: 'DV-R17-A05-W2',
        deviceName: 'R17 A05 recovery host',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.localOnly,
        activeSyncTransport: 'local',
      );
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        jsonEncode(<String, Object?>{
          'accountToken': 'r17-a05-account-token',
        }),
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(identity.toJson()),
      );
      await LocalDatabaseService.flushPendingWrites();
      final store = AppStore();
      await store.runtime.initialize();

      try {
        final runtimeBefore = store.runtime.identity;
        final durableBefore = LocalDatabaseService.getString('app_identity_v1');
        var claimRequests = 0;
        var nonClaimRequests = 0;
        final service = DirectControlPlaneService(
          store,
          client: MockClient((request) async {
            if (request.url.path == '/api/sync/recovery/claim') {
              claimRequests++;
              return http.Response(
                jsonEncode(<String, Object?>{
                  'ok': true,
                  'branchId': 'BR-R17-A05-NEW',
                  'deviceToken': 'r17-a05-recovered-device-token',
                  'hostDeviceId': 'DV-R17-A05-W2',
                }),
                200,
                headers: const <String, String>{
                  'content-type': 'application/json',
                },
              );
            }
            nonClaimRequests++;
            return http.Response('{}', 500);
          }),
        );
        const trigger = 'r17_a05_sys005_abort_identity_write';
        await db.customStatement('''
          CREATE TRIGGER $trigger BEFORE INSERT ON settings
          WHEN NEW.key = 'app_identity_v1'
          BEGIN SELECT RAISE(ABORT, 'injected recovery identity write failure'); END
        ''');

        final result = await service.recoverExistingStoreFromDirect(
          const VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'https://r17-a05-recovery.example.invalid',
          ),
          storeId: 'ST-R17-A05-NEW',
          branchId: 'BR-R17-A05-NEW',
        );

        expect(result.ok, isFalse);
        expect(result.message, contains('injected recovery identity write failure'));
        expect(claimRequests, 1);
        expect(nonClaimRequests, 0);
        expect(store.runtime.identity.toJson(), runtimeBefore.toJson());
        expect(LocalDatabaseService.getString('app_identity_v1'), durableBefore);
        final durableRows = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).get();
        expect(durableRows, hasLength(1));
        expect(jsonDecode(durableRows.single.read<String>('value')),
            jsonDecode(durableBefore!));
      } finally {
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'AUD-T01C-R17-A05-W2-SYS005-N-01 Direct recovery applies a controlled Host snapshot and returns recovered identity',
    () async {
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2-NORMAL',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-OLD',
        branchId: 'BR-R17-A05-OLD',
        deviceId: 'DV-R17-A05-W2-NORMAL',
        deviceName: 'R17 A05 normal recovery host',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.localOnly,
        activeSyncTransport: 'local',
      );
      LocalDatabaseService.useInMemoryStoreForTesting(<String, String>{
        'account_auth_cache_v1': jsonEncode(<String, Object?>{
          'accountToken': 'r17-a05-account-token',
        }),
        'app_identity_v1': jsonEncode(identity.toJson()),
      });
      final store = AppStore();
      await store.runtime.initialize();

      HttpServer? relayServer;
      final sockets = <WebSocket>[];
      try {
        final recovered = store.runtime.identity.copyWith(
          storeId: 'ST-R17-A05-RECOVERED',
          branchId: 'BR-R17-A05-RECOVERED',
          hostDeviceId: store.sync.deviceId,
          deviceToken: 'r17-a05-recovered-device-token',
          deviceRole: DeviceRole.host,
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        );
        await store.runtime.recoverExistingStoreIdentity(
          storeId: recovered.storeId,
          branchId: recovered.branchId,
          hostDeviceId: recovered.hostDeviceId,
          deviceToken: recovered.deviceToken,
          deviceRole: recovered.deviceRole,
          syncMode: recovered.syncMode,
        );
        final snapshotProduct = Product(
          id: 'R17-A05-SYS005-RESTORE-PRODUCT',
          name: 'Snapshot inventory record',
          code: 'R17-A05-SYS005',
          price: 17,
          cost: 9,
          stock: 23,
          category: 'R17 recovery witness',
        );
        await store.catalog.addOrUpdateProduct(snapshotProduct);
        final chunks = await store.sync.exportSnapshotChunks(kind: 'full_store');
        expect(chunks, isNotEmpty);
        final manifest = Map<String, dynamic>.from(
          chunks.first['snapshotManifest'] as Map,
        );
        await store.runtime.recoverExistingStoreIdentity(
          storeId: identity.storeId,
          branchId: identity.branchId,
          hostDeviceId: identity.hostDeviceId,
          deviceToken: identity.deviceToken,
          deviceRole: identity.deviceRole,
          syncMode: identity.syncMode,
        );
        await store.catalog.addOrUpdateProduct(
          snapshotProduct.copyWith(name: 'Locally altered before recovery'),
        );
        expect(
          store.catalog.productById(snapshotProduct.id)?.name,
          'Locally altered before recovery',
        );

        relayServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final requestKinds = <String>[];
        relayServer.listen((request) async {
          if (WebSocketTransformer.isUpgradeRequest(request)) {
            final socket = await WebSocketTransformer.upgrade(request);
            sockets.add(socket);
            socket.listen((raw) {
              final packet = jsonDecode(raw.toString()) as Map<String, dynamic>;
              final kind = (packet['requestKind'] ?? '').toString();
              if (kind.isEmpty) return;
              requestKinds.add(kind);
              final response = <String, Object?>{
                'type': 'relay_response',
                'requestId': packet['requestId'],
                'ok': true,
              };
              if (kind == 'direct_snapshot_manifest') {
                response.addAll(<String, Object?>{
                  'jobId': chunks.first['jobId'],
                  'snapshotManifest': manifest,
                  'totalChunks': chunks.length,
                  'snapshotFormat': chunks.first['snapshotFormat'],
                  'snapshotVersion': chunks.first['snapshotVersion'],
                  'snapshotKind': 'full_store',
                  'syncGeneratedAt': chunks.first['generatedAt'],
                  'syncGeneratedSequence': 1,
                  'hostSnapshotGeneration': 'r17-a05-generation-1',
                  'snapshotGeneration': 'r17-a05-generation-1',
                });
              } else if (kind == 'direct_snapshot_chunk') {
                final ordinal = (packet['ordinal'] as num).toInt();
                response.addAll(<String, Object?>{
                  'ordinal': ordinal,
                  'totalChunks': chunks.length,
                  'chunk': chunks[ordinal],
                });
              }
              socket.add(jsonEncode(response));
            });
          } else {
            request.response.statusCode = HttpStatus.ok;
            request.response.headers.contentType = ContentType.json;
            request.response.write(jsonEncode(<String, Object?>{
              'ticket': 'r17-a05-local-ticket',
            }));
            await request.response.close();
          }
        });

        final service = DirectControlPlaneService(
          store,
          client: MockClient((request) async {
            if (request.url.path == '/api/sync/realtime-ticket') {
              return http.Response('{"ticket":"r17-a05-local-ticket"}', 200);
            }
            return http.Response('{"ok":true}', 200);
          }),
        );
        final result = await service.recoverExistingStoreFromDirect(
          VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'http://127.0.0.1:${relayServer.port}',
          ),
          storeId: 'ST-R17-A05-RECOVERED',
          branchId: 'BR-R17-A05-RECOVERED',
        );

        expect(result.ok, isTrue);
        expect(result.restoredSnapshot, isTrue);
        expect(result.identity?.storeId, 'ST-R17-A05-RECOVERED');
        expect(result.identity?.branchId, 'BR-R17-A05-RECOVERED');
        expect(result.identity?.deviceToken, 'r17-a05-recovered-device-token');
        expect(store.runtime.identity.storeId, 'ST-R17-A05-RECOVERED');
        expect(store.runtime.identity.branchId, 'BR-R17-A05-RECOVERED');
        expect(
          store.catalog.productById(snapshotProduct.id)?.name,
          'Snapshot inventory record',
        );
        expect(requestKinds, containsAll(<String>[
          'direct_snapshot_manifest',
          'direct_snapshot_chunk',
          'direct_snapshot_release',
        ]));
      } finally {
        for (final socket in sockets) {
          await socket.close();
        }
        await relayServer?.close(force: true);
        store.dispose();
        await LocalDatabaseService.resetForTesting();
      }
    },
  );
}
