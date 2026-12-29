import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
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

  test(
    'AUD-T01C-R17-A05-W2-SYS005-PHYS-01 Direct recovery writes identity and product rows visible through independent SQLite reads',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys005-physical-',
      );
      final db = VentioDriftDatabase(
        NativeDatabase(
          File('${directory.path}${Platform.pathSeparator}recovery.sqlite'),
        ),
      );
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2-PHYS',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-OLD',
        branchId: 'BR-R17-A05-OLD',
        deviceId: 'DV-R17-A05-W2-PHYS',
        deviceName: 'R17 A05 physical recovery host',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.localOnly,
        activeSyncTransport: 'local',
      );
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        jsonEncode(<String, Object?>{
          'accountToken': 'r17-a05-physical-account-token',
        }),
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(identity.toJson()),
      );
      await LocalDatabaseService.flushPendingWrites();
      final store = AppStore();
      await store.runtime.initialize();
      HttpServer? relayServer;
      final sockets = <WebSocket>[];
      try {
        final recovered = store.runtime.identity.copyWith(
          storeId: 'ST-R17-A05-PHYSICAL',
          branchId: 'BR-R17-A05-PHYSICAL',
          hostDeviceId: store.sync.deviceId,
          deviceToken: 'r17-a05-physical-device-token',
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
        final product = Product(
          id: 'R17-A05-SYS005-PHYSICAL-PRODUCT',
          name: 'Durable recovery snapshot product',
          code: 'R17-A05-PHYSICAL',
          price: 33,
          cost: 11,
          stock: 7,
          category: 'R17 physical witness',
        );
        await store.catalog.addOrUpdateProduct(product);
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
          product.copyWith(name: 'Physical pre-recovery product'),
        );
        await LocalDatabaseService.flushPendingWrites();

        Future<Map<String, Object?>?> readSetting(String key) async {
          final rows = await db.customSelect(
            'SELECT value FROM settings WHERE key = ?',
            variables: <Variable<Object>>[Variable<String>(key)],
          ).get();
          return rows.isEmpty
              ? null
              : <String, Object?>{'value': rows.single.read<String>('value')};
        }

        Future<Map<String, Object?>?> readProductRow() async {
          final rows = await db.customSelect(
            'SELECT id, payload_json FROM products WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(product.id)],
          ).get();
          return rows.isEmpty ? null : rows.single.data;
        }

        final identityBefore = await readSetting('app_identity_v1');
        final productBefore = await readProductRow();
        expect(identityBefore, isNotNull);
        expect(productBefore, isNotNull);
        final durableIdentityBefore = jsonDecode(
          identityBefore!['value']! as String,
        ) as Map<String, dynamic>;
        expect(durableIdentityBefore['storeId'], 'ST-R17-A05-OLD');
        expect(durableIdentityBefore['branchId'], 'BR-R17-A05-OLD');
        expect(
          (jsonDecode(productBefore!['payload_json']! as String)
              as Map<String, dynamic>)['name'],
          'Physical pre-recovery product',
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
                  'hostSnapshotGeneration': 'r17-a05-physical-generation',
                  'snapshotGeneration': 'r17-a05-physical-generation',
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
            request.response.write('{"ticket":"r17-a05-physical-ticket"}');
            await request.response.close();
          }
        });

        final service = DirectControlPlaneService(
          store,
          client: MockClient((request) async => request.url.path ==
                  '/api/sync/realtime-ticket'
              ? http.Response('{"ticket":"r17-a05-physical-ticket"}', 200)
              : http.Response('{"ok":true}', 200)),
        );
        final result = await service.recoverExistingStoreFromDirect(
          VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'http://127.0.0.1:${relayServer.port}',
          ),
          storeId: 'ST-R17-A05-PHYSICAL',
          branchId: 'BR-R17-A05-PHYSICAL',
        );
        await LocalDatabaseService.flushPendingWrites();

        final identityAfter = await readSetting('app_identity_v1');
        final mirrorRows = await db.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
        ).get();
        final apiBaseAfter = await readSetting('vps_api_base_url');
        final cursorRows = await db.customSelect(
          "SELECT key FROM settings WHERE key = 'direct_last_pull_cursor'",
        ).get();
        final cursorMirrorRows = await db.customSelect(
          "SELECT key FROM local_key_values WHERE key = 'direct_last_pull_cursor'",
        ).get();
        final productAfter = await readProductRow();
        expect(result.ok, isTrue);
        expect(result.restoredSnapshot, isTrue);
        expect(identityAfter, isNotNull);
        expect(mirrorRows, hasLength(1));
        expect(apiBaseAfter?['value'], 'http://127.0.0.1:${relayServer.port}');
        expect(cursorRows, isEmpty);
        expect(cursorMirrorRows, isEmpty);
        expect(productAfter, isNotNull);

        final durableIdentity = jsonDecode(
          identityAfter!['value']! as String,
        ) as Map<String, dynamic>;
        final mirrorIdentity = jsonDecode(
          mirrorRows.single.read<String>('value'),
        ) as Map<String, dynamic>;
        final durableProduct = jsonDecode(
          productAfter!['payload_json']! as String,
        ) as Map<String, dynamic>;
        expect(durableIdentity['storeId'], result.identity?.storeId);
        expect(durableIdentity['branchId'], result.identity?.branchId);
        expect(durableIdentity['deviceToken'], result.identity?.deviceToken);
        expect(durableIdentity['syncMode'], result.identity?.syncMode.name);
        expect(mirrorIdentity['storeId'], durableIdentity['storeId']);
        expect(durableProduct['name'], 'Durable recovery snapshot product');
        expect(
          durableProduct['name'],
          store.catalog.productById(product.id)?.name,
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
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'AUD-T01C-R17-A05-W2-SYS005-RESTART-01 recovered identity and product survive reopening the same SQLite file',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys005-restart-',
      );
      final databasePath =
          '${directory.path}${Platform.pathSeparator}recovery.sqlite';
      var db = VentioDriftDatabase(NativeDatabase(File(databasePath)));
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2-RESTART',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-OLD',
        branchId: 'BR-R17-A05-OLD',
        deviceId: 'DV-R17-A05-W2-RESTART',
        deviceName: 'R17 A05 restart recovery host',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.localOnly,
        activeSyncTransport: 'local',
      );
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        jsonEncode(<String, Object?>{
          'accountToken': 'r17-a05-restart-account-token',
        }),
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(identity.toJson()),
      );
      await LocalDatabaseService.flushPendingWrites();
      var store = AppStore();
      await store.runtime.initialize();
      HttpServer? relayServer;
      final sockets = <WebSocket>[];
      try {
        final recovered = store.runtime.identity.copyWith(
          storeId: 'ST-R17-A05-RESTART',
          branchId: 'BR-R17-A05-RESTART',
          hostDeviceId: store.sync.deviceId,
          deviceToken: 'r17-a05-restart-device-token',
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
        final product = Product(
          id: 'R17-A05-SYS005-RESTART-PRODUCT',
          name: 'Restart snapshot product',
          code: 'R17-A05-RESTART',
          price: 21,
          cost: 8,
          stock: 14,
          category: 'R17 restart witness',
        );
        await store.catalog.addOrUpdateProduct(product);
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
          product.copyWith(name: 'Restart local preimage'),
        );
        await LocalDatabaseService.flushPendingWrites();

        relayServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        relayServer.listen((request) async {
          if (WebSocketTransformer.isUpgradeRequest(request)) {
            final socket = await WebSocketTransformer.upgrade(request);
            sockets.add(socket);
            socket.listen((raw) {
              final packet = jsonDecode(raw.toString()) as Map<String, dynamic>;
              final kind = (packet['requestKind'] ?? '').toString();
              if (kind.isEmpty) return;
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
                  'hostSnapshotGeneration': 'r17-a05-restart-generation',
                  'snapshotGeneration': 'r17-a05-restart-generation',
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
            request.response.write('{"ticket":"r17-a05-restart-ticket"}');
            await request.response.close();
          }
        });
        final service = DirectControlPlaneService(
          store,
          client: MockClient((request) async => request.url.path ==
                  '/api/sync/realtime-ticket'
              ? http.Response('{"ticket":"r17-a05-restart-ticket"}', 200)
              : http.Response('{"ok":true}', 200)),
        );
        final result = await service.recoverExistingStoreFromDirect(
          VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'http://127.0.0.1:${relayServer.port}',
          ),
          storeId: 'ST-R17-A05-RESTART',
          branchId: 'BR-R17-A05-RESTART',
        );
        expect(result.ok, isTrue);
        expect(result.restoredSnapshot, isTrue);
        expect(store.runtime.identity.storeId, 'ST-R17-A05-RESTART');
        expect(store.catalog.productById(product.id)?.name,
            'Restart snapshot product');
        await LocalDatabaseService.flushPendingWrites();

        store.dispose();
        await LocalDatabaseService.resetForTesting();
        db = VentioDriftDatabase(NativeDatabase(File(databasePath)));
        await db.initializeFoundation();
        await LocalDatabaseService.useSqliteDatabaseForTesting(db);
        store = AppStore();
        await store.runtime.initialize();
        final reopenedIdentityRows = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).get();
        final reopenedProductRows = await db.customSelect(
          'SELECT payload_json FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).get();
        expect(reopenedIdentityRows, hasLength(1));
        expect(reopenedProductRows, hasLength(1));
        final reopenedIdentity = jsonDecode(
          reopenedIdentityRows.single.read<String>('value'),
        ) as Map<String, dynamic>;
        final reopenedProduct = jsonDecode(
          reopenedProductRows.single.read<String>('payload_json'),
        ) as Map<String, dynamic>;
        expect(reopenedIdentity['storeId'], 'ST-R17-A05-RESTART');
        expect(reopenedIdentity['branchId'], 'BR-R17-A05-RESTART');
        expect(reopenedIdentity['deviceToken'], 'r17-a05-restart-device-token');
        expect(store.runtime.identity.storeId, 'ST-R17-A05-RESTART');
        expect(store.runtime.identity.branchId, 'BR-R17-A05-RESTART');
        expect(reopenedProduct['name'], 'Restart snapshot product');
        expect(store.catalog.productById(product.id)?.name,
            'Restart snapshot product');
      } finally {
        for (final socket in sockets) {
          await socket.close();
        }
        await relayServer?.close(force: true);
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'AUD-T01C-R17-A05-W2-SYS005-RETRY-01 replaying identical Direct recovery repeats remote effects and leaves one coherent local state',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys005-retry-',
      );
      final db = VentioDriftDatabase(
        NativeDatabase(
          File('${directory.path}${Platform.pathSeparator}recovery.sqlite'),
        ),
      );
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2-RETRY',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-OLD',
        branchId: 'BR-R17-A05-OLD',
        deviceId: 'DV-R17-A05-W2-RETRY',
        deviceName: 'R17 A05 replay recovery host',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.localOnly,
        activeSyncTransport: 'local',
      );
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        jsonEncode(<String, Object?>{
          'accountToken': 'r17-a05-retry-account-token',
        }),
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(identity.toJson()),
      );
      await LocalDatabaseService.flushPendingWrites();
      final store = AppStore();
      await store.runtime.initialize();
      HttpServer? relayServer;
      final sockets = <WebSocket>[];
      try {
        final recovered = store.runtime.identity.copyWith(
          storeId: 'ST-R17-A05-RETRY',
          branchId: 'BR-R17-A05-RETRY',
          hostDeviceId: store.sync.deviceId,
          deviceToken: 'r17-a05-retry-device-token',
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
        final product = Product(
          id: 'R17-A05-SYS005-RETRY-PRODUCT',
          name: 'Stable replay snapshot product',
          code: 'R17-A05-RETRY',
          price: 41,
          cost: 13,
          stock: 19,
          category: 'R17 retry witness',
        );
        await store.catalog.addOrUpdateProduct(product);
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
          product.copyWith(name: 'Retry local preimage'),
        );
        await LocalDatabaseService.flushPendingWrites();

        relayServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        var manifestRequests = 0;
        var chunkRequests = 0;
        var releaseRequests = 0;
        relayServer.listen((request) async {
          if (WebSocketTransformer.isUpgradeRequest(request)) {
            final socket = await WebSocketTransformer.upgrade(request);
            sockets.add(socket);
            socket.listen((raw) {
              final packet = jsonDecode(raw.toString()) as Map<String, dynamic>;
              final kind = (packet['requestKind'] ?? '').toString();
              if (kind.isEmpty) return;
              final response = <String, Object?>{
                'type': 'relay_response',
                'requestId': packet['requestId'],
                'ok': true,
              };
              if (kind == 'direct_snapshot_manifest') {
                manifestRequests++;
                response.addAll(<String, Object?>{
                  'jobId': chunks.first['jobId'],
                  'snapshotManifest': manifest,
                  'totalChunks': chunks.length,
                  'snapshotFormat': chunks.first['snapshotFormat'],
                  'snapshotVersion': chunks.first['snapshotVersion'],
                  'snapshotKind': 'full_store',
                  'syncGeneratedAt': chunks.first['generatedAt'],
                  'syncGeneratedSequence': 1,
                  'hostSnapshotGeneration': 'r17-a05-retry-generation',
                  'snapshotGeneration': 'r17-a05-retry-generation',
                });
              } else if (kind == 'direct_snapshot_chunk') {
                chunkRequests++;
                final ordinal = (packet['ordinal'] as num).toInt();
                response.addAll(<String, Object?>{
                  'ordinal': ordinal,
                  'totalChunks': chunks.length,
                  'chunk': chunks[ordinal],
                });
              } else if (kind == 'direct_snapshot_release') {
                releaseRequests++;
              }
              socket.add(jsonEncode(response));
            });
          } else {
            request.response.statusCode = HttpStatus.ok;
            request.response.write('{"ticket":"r17-a05-retry-ticket"}');
            await request.response.close();
          }
        });

        var claimRequests = 0;
        final claimBodies = <Map<String, dynamic>>[];
        final service = DirectControlPlaneService(
          store,
          client: MockClient((request) async {
            if (request.url.path == '/api/sync/recovery/claim') {
              claimRequests++;
              claimBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
              return http.Response(
                jsonEncode(<String, Object?>{
                  'ok': true,
                  'branchId': 'BR-R17-A05-RETRY',
                  'deviceToken': 'r17-a05-retry-device-token',
                  'hostDeviceId': 'DV-R17-A05-W2-RETRY',
                }),
                200,
              );
            }
            if (request.url.path == '/api/sync/realtime-ticket') {
              return http.Response('{"ticket":"r17-a05-retry-ticket"}', 200);
            }
            return http.Response('{"ok":true}', 200);
          }),
        );
        final settings = VpsControlPlaneSettings(
          enabled: true,
          apiBaseUrl: 'http://127.0.0.1:${relayServer.port}',
        );
        final first = await service.recoverExistingStoreFromDirect(
          settings,
          storeId: 'ST-R17-A05-RETRY',
          branchId: 'BR-R17-A05-RETRY',
        );
        final firstState = store.runtime.identity.toJson();
        final firstProductName = store.catalog.productById(product.id)?.name;
        final second = await service.recoverExistingStoreFromDirect(
          settings,
          storeId: 'ST-R17-A05-RETRY',
          branchId: 'BR-R17-A05-RETRY',
        );
        await LocalDatabaseService.flushPendingWrites();

        final durableIdentityRows = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).get();
        final durableProductRows = await db.customSelect(
          'SELECT payload_json FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).get();
        expect(first.ok, isTrue);
        expect(second.ok, isTrue);
        expect(first.restoredSnapshot, isTrue);
        expect(second.restoredSnapshot, isTrue);
        expect(firstProductName, 'Stable replay snapshot product');
        expect(store.runtime.identity.toJson(), firstState);
        expect(store.catalog.productById(product.id)?.name, firstProductName);
        expect(claimRequests, 2);
        expect(claimBodies, hasLength(2));
        expect(claimBodies[1], claimBodies[0]);
        expect(claimBodies.first.containsKey('requestId'), isFalse);
        expect(claimBodies.first.containsKey('idempotencyKey'), isFalse);
        expect(manifestRequests, 2);
        expect(chunkRequests, chunks.length * 2);
        expect(releaseRequests, 2);
        expect(durableIdentityRows, hasLength(1));
        expect(durableProductRows, hasLength(1));
        final durableIdentity = jsonDecode(
          durableIdentityRows.single.read<String>('value'),
        ) as Map<String, dynamic>;
        final durableProduct = jsonDecode(
          durableProductRows.single.read<String>('payload_json'),
        ) as Map<String, dynamic>;
        expect(durableIdentity['storeId'], 'ST-R17-A05-RETRY');
        expect(durableIdentity['branchId'], 'BR-R17-A05-RETRY');
        expect(durableIdentity['deviceToken'], 'r17-a05-retry-device-token');
        expect(durableProduct['name'], 'Stable replay snapshot product');
      } finally {
        for (final socket in sockets) {
          await socket.close();
        }
        await relayServer?.close(force: true);
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'AUD-T01C-R17-A05-W2-SYS005-REV-01 failed snapshot manifest leaves recovered identity fields without applying business data',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys005-reversal-',
      );
      final db = VentioDriftDatabase(
        NativeDatabase(
          File('${directory.path}${Platform.pathSeparator}recovery.sqlite'),
        ),
      );
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2-REVERSAL',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-OLD',
        branchId: 'BR-R17-A05-OLD',
        deviceId: 'DV-R17-A05-W2-REVERSAL',
        deviceName: 'R17 A05 reversal recovery host',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.localOnly,
        activeSyncTransport: 'local',
      );
      await LocalDatabaseService.setString(
        'account_auth_cache_v1',
        jsonEncode(<String, Object?>{
          'accountToken': 'r17-a05-reversal-account-token',
        }),
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(identity.toJson()),
      );
      await LocalDatabaseService.flushPendingWrites();
      final store = AppStore();
      await store.runtime.initialize();
      HttpServer? relayServer;
      final sockets = <WebSocket>[];
      try {
        final product = Product(
          id: 'R17-A05-SYS005-REVERSAL-PRODUCT',
          name: 'Pre-recovery business value',
          code: 'R17-A05-REVERSAL',
          price: 18,
          cost: 6,
          stock: 12,
          category: 'R17 reversal witness',
        );
        await store.catalog.addOrUpdateProduct(product);
        await LocalDatabaseService.flushPendingWrites();
        final runtimeIdentityBefore = store.runtime.identity.toJson();
        final identityBeforeRows = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).get();
        final productBeforeRows = await db.customSelect(
          'SELECT payload_json FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).get();
        expect(identityBeforeRows, hasLength(1));
        expect(productBeforeRows, hasLength(1));
        final identityBefore = jsonDecode(
          identityBeforeRows.single.read<String>('value'),
        ) as Map<String, dynamic>;
        final productBefore = jsonDecode(
          productBeforeRows.single.read<String>('payload_json'),
        ) as Map<String, dynamic>;

        relayServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        var manifestRequests = 0;
        var chunkRequests = 0;
        var releaseRequests = 0;
        final socketErrors = <String>[];
        relayServer.listen((request) async {
          if (WebSocketTransformer.isUpgradeRequest(request)) {
            final socket = await WebSocketTransformer.upgrade(request);
            sockets.add(socket);
            socket.listen((raw) {
              final packet = jsonDecode(raw.toString()) as Map<String, dynamic>;
              final kind = (packet['requestKind'] ?? '').toString();
              if (kind == 'direct_snapshot_manifest') manifestRequests++;
              if (kind == 'direct_snapshot_chunk') chunkRequests++;
              if (kind == 'direct_snapshot_release') releaseRequests++;
              if (kind.isEmpty) return;
              if (kind == 'direct_snapshot_manifest') {
                socketErrors.add('controlled manifest unavailable');
                socket.add(jsonEncode(<String, Object?>{
                  'type': 'relay_response',
                  'requestId': packet['requestId'],
                  'ok': false,
                  'error': 'controlled manifest unavailable',
                }));
              } else {
                socket.add(jsonEncode(<String, Object?>{
                  'type': 'relay_response',
                  'requestId': packet['requestId'],
                  'ok': true,
                }));
              }
            });
          } else {
            request.response.statusCode = HttpStatus.ok;
            request.response.write('{"ticket":"r17-a05-reversal-ticket"}');
            await request.response.close();
          }
        });
        var claimRequests = 0;
        final service = DirectControlPlaneService(
          store,
          client: MockClient((request) async {
            if (request.url.path == '/api/sync/recovery/claim') {
              claimRequests++;
              return http.Response(
                '{"ok":true,"branchId":"BR-R17-A05-RECOVERED","deviceToken":"r17-a05-reversal-device-token","hostDeviceId":"DV-R17-A05-W2-REVERSAL"}',
                200,
              );
            }
            if (request.url.path == '/api/sync/realtime-ticket') {
              return http.Response('{"ticket":"r17-a05-reversal-ticket"}', 200);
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
        await LocalDatabaseService.flushPendingWrites();

        final identityAfterRows = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).get();
        final productAfterRows = await db.customSelect(
          'SELECT payload_json FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).get();
        expect(result.ok, isFalse);
        expect(result.message, contains('controlled manifest unavailable'));
        expect(claimRequests, 1);
        expect(manifestRequests, 1);
        expect(chunkRequests, 0);
        expect(releaseRequests, 0);
        expect(socketErrors, <String>['controlled manifest unavailable']);
        expect(identityAfterRows, hasLength(1));
        expect(productAfterRows, hasLength(1));
        final identityAfter = jsonDecode(
          identityAfterRows.single.read<String>('value'),
        ) as Map<String, dynamic>;
        final productAfter = jsonDecode(
          productAfterRows.single.read<String>('payload_json'),
        ) as Map<String, dynamic>;
        expect(runtimeIdentityBefore['storeId'], 'ST-R17-A05-OLD');
        expect(identityBefore['storeId'], 'ST-R17-A05-OLD');
        expect(identityAfter['storeId'], 'ST-R17-A05-RECOVERED');
        expect(identityAfter['branchId'], 'BR-R17-A05-RECOVERED');
        expect(identityAfter['deviceToken'], 'r17-a05-reversal-device-token');
        expect(identityAfter['syncMode'], SyncMode.localOnly.name);
        expect(store.runtime.identity.storeId, 'ST-R17-A05-RECOVERED');
        expect(store.runtime.identity.syncMode, SyncMode.localOnly);
        expect(productAfter, productBefore);
        expect(productAfter['name'], 'Pre-recovery business value');
        expect(store.catalog.productById(product.id)?.name,
            'Pre-recovery business value');
      } finally {
        for (final socket in sockets) {
          await socket.close();
        }
        await relayServer?.close(force: true);
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'AUD-T01C-R17-A05-W2-SYS005-SYNC-01 Direct recovery reads Host snapshot through relay without a peer chunk ACK exchange',
    () async {
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2-SYNC',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-OLD',
        branchId: 'BR-R17-A05-OLD',
        deviceId: 'DV-R17-A05-W2-SYNC',
        deviceName: 'R17 A05 sync recovery host',
        deviceRole: DeviceRole.host,
        syncMode: SyncMode.localOnly,
        activeSyncTransport: 'local',
      );
      LocalDatabaseService.useInMemoryStoreForTesting(<String, String>{
        'account_auth_cache_v1': jsonEncode(<String, Object?>{
          'accountToken': 'r17-a05-sync-account-token',
        }),
        'app_identity_v1': jsonEncode(identity.toJson()),
      });
      final store = AppStore();
      await store.runtime.initialize();
      HttpServer? relayServer;
      final sockets = <WebSocket>[];
      try {
        final recovered = store.runtime.identity.copyWith(
          storeId: 'ST-R17-A05-SYNC',
          branchId: 'BR-R17-A05-SYNC',
          hostDeviceId: store.sync.deviceId,
          deviceToken: 'r17-a05-sync-device-token',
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
        final product = Product(
          id: 'R17-A05-SYS005-SYNC-PRODUCT',
          name: 'Relay supplied inventory record',
          code: 'R17-A05-SYNC',
          price: 51,
          cost: 17,
          stock: 26,
          category: 'R17 sync witness',
        );
        await store.catalog.addOrUpdateProduct(product);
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
          product.copyWith(name: 'Local pre-recovery inventory record'),
        );

        relayServer = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
        final relayRequests = <Map<String, dynamic>>[];
        relayServer.listen((request) async {
          if (WebSocketTransformer.isUpgradeRequest(request)) {
            final socket = await WebSocketTransformer.upgrade(request);
            sockets.add(socket);
            socket.listen((raw) {
              final packet = jsonDecode(raw.toString()) as Map<String, dynamic>;
              final kind = (packet['requestKind'] ?? '').toString();
              if (kind.isEmpty) return;
              relayRequests.add(packet);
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
                  'hostSnapshotGeneration': 'r17-a05-sync-generation',
                  'snapshotGeneration': 'r17-a05-sync-generation',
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
            request.response.write('{"ticket":"r17-a05-sync-ticket"}');
            await request.response.close();
          }
        });
        final service = DirectControlPlaneService(
          store,
          client: MockClient((request) async {
            if (request.url.path == '/api/sync/recovery/claim') {
              return http.Response(
                '{"ok":true,"branchId":"BR-R17-A05-SYNC","deviceToken":"r17-a05-sync-device-token","hostDeviceId":"DV-R17-A05-W2-SYNC"}',
                200,
              );
            }
            if (request.url.path == '/api/sync/realtime-ticket') {
              return http.Response('{"ticket":"r17-a05-sync-ticket"}', 200);
            }
            return http.Response('{"ok":true}', 200);
          }),
        );
        final result = await service.recoverExistingStoreFromDirect(
          VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'http://127.0.0.1:${relayServer.port}',
          ),
          storeId: 'ST-R17-A05-SYNC',
          branchId: 'BR-R17-A05-SYNC',
        );

        expect(result.ok, isTrue);
        expect(result.restoredSnapshot, isTrue);
        final requestKinds = relayRequests
            .map((request) => request['requestKind'])
            .toList(growable: false);
        expect(requestKinds.first, 'direct_snapshot_manifest');
        expect(
          requestKinds.where((kind) => kind == 'direct_snapshot_chunk'),
          hasLength(chunks.length),
        );
        expect(requestKinds.last, 'direct_snapshot_release');
        expect(requestKinds, isNot(contains('direct_snapshot_ack')));
        final manifestRequest = relayRequests.first;
        expect(manifestRequest['storeId'], 'ST-R17-A05-SYNC');
        expect(manifestRequest['branchId'], 'BR-R17-A05-SYNC');
        expect(manifestRequest['deviceId'], store.sync.deviceId);
        expect(manifestRequest['snapshotKind'], 'full_store');
        expect(store.catalog.productById(product.id)?.name,
            'Relay supplied inventory record');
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
