import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/core/sync_unified/sync_contracts.dart';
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
    'AUD-T01C-R17-A05-W2-SYS005-PHYS-01 Direct recovery writes identity and product rows visible through independent SQLite reads — a late settings write fault preserves the entire prior Store',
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
        await LocalDatabaseService.setString(
          'vps_api_base_url',
          'https://prior-direct.example.test',
        );
        await LocalDatabaseService.setString(
          'direct_last_pull_cursor',
          '2026-07-01T10:00:00Z',
        );
        final apiBaseBefore = await readSetting('vps_api_base_url');
        final cursorBefore = await readSetting('direct_last_pull_cursor');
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

        final claimIds = <String>[];
        final client = MockClient((request) async {
          switch (request.url.path) {
            case '/api/sync/realtime-ticket':
              return http.Response('{"ticket":"r17-a05-physical-ticket"}', 200);
            case '/api/sync/recovery/claim':
              final claim = jsonDecode(request.body) as Map<String, dynamic>;
              claimIds.add(claim['requestId'] as String);
              return http.Response(jsonEncode({
                'ok': true,
                'branchId': recovered.branchId,
                'hostDeviceId': recovered.deviceId,
                'deviceToken': recovered.deviceToken,
              }), 200);
            case '/api/sync/host-heartbeat':
              return http.Response('{"ok":true}', 200);
            default:
              return http.Response('{}', 404);
          }
        });
        addTearDown(client.close);
        final service = DirectControlPlaneService(store, client: client);
        final settings = VpsControlPlaneSettings(
          enabled: true,
          apiBaseUrl: 'http://127.0.0.1:${relayServer.port}',
        );
        Future<DirectStoreRecoveryResult> recover() =>
            service.recoverExistingStoreFromDirect(
              settings,
              storeId: recovered.storeId,
              branchId: recovered.branchId,
            );
        final runtimeIdentityBefore = store.runtime.identity.toJson();
        await db.customStatement('''
          CREATE TRIGGER abort_claimed_host_recovery_settings
          BEFORE INSERT ON local_key_values
          WHEN NEW.key = 'vps_api_base_url'
          BEGIN SELECT RAISE(ABORT, 'controlled Host settings write failure'); END
        ''');
        await db.customStatement('''
          CREATE TRIGGER abort_claimed_host_recovery_settings_update
          BEFORE UPDATE ON local_key_values
          WHEN NEW.key = 'vps_api_base_url'
          BEGIN SELECT RAISE(ABORT, 'controlled Host settings write failure'); END
        ''');
        final failed = await recover();
        expect(failed.ok, isFalse);
        expect(failed.message, contains('controlled Host settings write failure'));
        expect(store.runtime.identity.toJson(), runtimeIdentityBefore);
        expect(await readSetting('app_identity_v1'), identityBefore);
        expect(await readSetting('vps_api_base_url'), apiBaseBefore);
        expect(await readSetting('direct_last_pull_cursor'), cursorBefore);
        expect(await readProductRow(), productBefore);
        expect(store.catalog.productById(product.id)?.name,
            'Physical pre-recovery product');
        await db.customStatement('DROP TRIGGER abort_claimed_host_recovery_settings');
        await db.customStatement(
          'DROP TRIGGER abort_claimed_host_recovery_settings_update',
        );
        final result = await recover();
        expect(claimIds, hasLength(2));
        expect(claimIds.last, claimIds.first);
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
    'AUD-T01C-R17-A05-W2-SYS005-RETRY-01 resumes Host publication without applying another snapshot',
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
        var heartbeatRequests = 0;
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
            if (request.url.path == '/api/sync/host-heartbeat') {
              heartbeatRequests++;
              if (heartbeatRequests == 1) {
                throw const SocketException('controlled lost publication response');
              }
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
        final firstState = store.runtime.identity;
        final firstEventCount = (await db.customSelect(
          'SELECT COUNT(*) AS count FROM sync_events',
        ).getSingle()).read<int>('count');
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
        expect(first.ok, isFalse);
        expect(first.message, contains('Retry to confirm Host publication'));
        expect(second.ok, isTrue);
        expect(first.restoredSnapshot, isTrue);
        expect(second.restoredSnapshot, isTrue);
        expect(firstProductName, 'Stable replay snapshot product');
        expect(store.runtime.identity.storeId, firstState.storeId);
        expect(store.runtime.identity.branchId, firstState.branchId);
        expect(store.runtime.identity.deviceToken, firstState.deviceToken);
        expect(store.runtime.identity.syncMode, SyncMode.localOnly);
        final secondEventCount = (await db.customSelect(
          'SELECT COUNT(*) AS count FROM sync_events',
        ).getSingle()).read<int>('count');
        expect(secondEventCount, firstEventCount);
        expect(store.catalog.productById(product.id)?.name, firstProductName);
        expect(claimRequests, 2);
        expect(claimBodies, hasLength(2));
        expect(claimBodies[1], claimBodies[0]);
        expect(claimBodies.first['requestId'], first.requestId);
        expect(second.requestId, first.requestId);
        expect(heartbeatRequests, 2);
        expect(claimBodies.first.containsKey('idempotencyKey'), isFalse);
        expect(manifestRequests, 1);
        expect(chunkRequests, chunks.length);
        expect(releaseRequests, 1);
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
    'AUD-T01C-R17-A05-W2-SYS005-REV-01 failed manifest preserves local preimages and retains a resumable claim',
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
        final claimIntents = <String>[];
        List<String?> storedControlPlaneSettings() => [
          for (final key in const [
            'vps_api_base_url',
            'direct_last_pull_cursor',
            'direct_control_auto_sync_enabled',
            'direct_control_auto_sync_interval_seconds',
          ]) LocalDatabaseService.getString(key),
        ];
        final settingsBefore = storedControlPlaneSettings();
        final service = DirectControlPlaneService(
          store,
          client: MockClient((request) async {
            if (request.url.path == '/api/sync/recovery/claim') {
              claimRequests++;
              final requestId = (jsonDecode(request.body) as Map)['requestId'] as String;
              claimIntents.add(requestId);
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
        expect(identityAfter, identityBefore);
        expect(store.runtime.identity.toJson(), runtimeIdentityBefore);
        expect(storedControlPlaneSettings(), settingsBefore);
        final stageRow = await db.customSelect(
          "SELECT value FROM settings WHERE key LIKE 'direct_recovery_claim_intent_v1_%'",
        ).getSingle();
        final stage = jsonDecode(stageRow.read<String>('value')) as Map;
        expect(stage['stage'], 'snapshot_pending');
        expect(stage['requestId'], claimIntents.single);
        expect(stageRow.read<String>('value'), isNot(contains('r17-a05-reversal-device-token')));
        final retry = await service.recoverExistingStoreFromDirect(
          VpsControlPlaneSettings(
            enabled: true,
            apiBaseUrl: 'http://127.0.0.1:${relayServer.port}',
          ),
          storeId: 'ST-R17-A05-RECOVERED',
          branchId: 'BR-R17-A05-RECOVERED',
        );
        expect(retry.ok, isFalse);
        expect(claimIntents, [stage['requestId'], stage['requestId']]);
        expect(store.runtime.identity.toJson(), runtimeIdentityBefore);
        expect(storedControlPlaneSettings(), settingsBefore);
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

  test(
    'AUD-T01C-R17-A05-W2-SYS006-PREAPPLY-01 rejected Host snapshot chunk leaves Client identity product and pull cursor unchanged before import',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys006-failure-',
      );
      final db = VentioDriftDatabase(
        NativeDatabase(
          File('${directory.path}${Platform.pathSeparator}client.sqlite'),
        ),
      );
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2-CLIENT',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-CLIENT',
        branchId: 'BR-R17-A05-CLIENT',
        deviceId: 'DV-R17-A05-W2-CLIENT',
        hostDeviceId: 'DV-R17-A05-HOST',
        deviceName: 'R17 A05 rebuild client',
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        activeSyncTransport: 'direct',
        deviceToken: 'r17-a05-client-token',
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(identity.toJson()),
      );
      await LocalDatabaseService.flushPendingWrites();
      final store = AppStore();
      await store.runtime.initialize();
      final peer = _RejectFirstSnapshotChunkPeer();
      final session = DirectPeerRequestSession(peer);
      try {
        final product = Product(
          id: 'R17-A05-SYS006-CLIENT-PRODUCT',
          name: 'Client preimage product',
          code: 'R17-A05-SYS006',
          price: 29,
          cost: 10,
          stock: 4,
          category: 'R17 rebuild witness',
        );
        await store.catalog.addOrUpdateProduct(product);
        final cursor = DateTime.utc(2026, 2, 3, 4, 5, 6);
        final priorState = await SyncDeviceStateStore.save(
          store.runtime.identity,
          SyncDeviceStateStore.load(store.runtime.identity).copyWith(
            activeTransport: 'direct',
            lastAppliedSequence: 17,
            lastAckSequence: 17,
            directLastAppliedHostCursor: cursor,
            directLastAckCursor: cursor,
            directLastAppliedSequence: 17,
            directLastAckSequence: 17,
            lastSyncTransport: 'direct',
          ),
        );
        await LocalDatabaseService.flushPendingWrites();
        final runtimeIdentityBefore = store.runtime.identity.toJson();
        final durableIdentityBefore = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).getSingle();
        final durableProductBefore = await db.customSelect(
          'SELECT payload_json FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).getSingle();
        final durableStateBefore = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'host_authoritative_sync_device_state_v1'",
        ).getSingle();

        final result = await DirectClientSyncService(store, session)
            .rebuildFromHostSnapshot();
        await LocalDatabaseService.flushPendingWrites();

        final durableIdentityAfter = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).getSingle();
        final durableProductAfter = await db.customSelect(
          'SELECT payload_json FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).getSingle();
        final durableStateAfter = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'host_authoritative_sync_device_state_v1'",
        ).getSingle();
        expect(result.ok, isFalse);
        expect(result.message, contains('Invalid Direct snapshot chunk'));
        expect(result.error.code, UnifiedSyncErrorCode.snapshotUnavailable);
        expect(peer.requests.map((item) => item['requestKind']), <String>[
          'direct_client_snapshot_manifest',
          'direct_client_snapshot_chunk',
        ]);
        expect(peer.rejectedStatusCodes, <int>[503]);
        expect(
          store.runtime.identity.toJson(),
          runtimeIdentityBefore,
        );
        expect(
          store.catalog.productById(product.id)?.name,
          'Client preimage product',
        );
        expect(
          jsonDecode(durableIdentityAfter.read<String>('value')),
          jsonDecode(durableIdentityBefore.read<String>('value')),
        );
        expect(
          jsonDecode(durableProductAfter.read<String>('payload_json')),
          jsonDecode(durableProductBefore.read<String>('payload_json')),
        );
        final stateAfter = SyncDeviceState.fromJson(
          jsonDecode(durableStateAfter.read<String>('value'))
              as Map<String, dynamic>,
          store.runtime.identity,
        );
        expect(stateAfter.toJson(), priorState.toJson());
        expect(stateAfter.directLastAppliedSequence, 17);
        expect(stateAfter.directLastAckSequence, 17);
        expect(stateAfter.directLastAppliedHostCursor, cursor);
      } finally {
        await session.close();
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'AUD-T01C-R17-A05-W2-SYS006-FA-01 failed transport cursor commit after snapshot import exposes a durable business data split',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys006-late-failure-',
      );
      final db = VentioDriftDatabase(
        NativeDatabase(
          File('${directory.path}${Platform.pathSeparator}client.sqlite'),
        ),
      );
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2-LATE-FAILURE',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-CLIENT',
        branchId: 'BR-R17-A05-CLIENT',
        deviceId: 'DV-R17-A05-W2-LATE-FAILURE',
        hostDeviceId: 'DV-R17-A05-HOST',
        deviceName: 'R17 A05 late failure client',
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        activeSyncTransport: 'direct',
        deviceToken: 'r17-a05-late-client-token',
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(identity.toJson()),
      );
      await LocalDatabaseService.flushPendingWrites();
      final store = AppStore();
      await store.runtime.initialize();
      final peer = _ProvideSnapshotChunksPeer(const <Map<String, dynamic>>[]);
      final session = DirectPeerRequestSession(peer);
      try {
        final product = Product(
          id: 'R17-A05-SYS006-LATE-PRODUCT',
          name: 'Client product before rebuild',
          code: 'R17-A05-SYS006-LATE',
          price: 37,
          cost: 12,
          stock: 8,
          category: 'R17 late failure witness',
        );
        await store.catalog.addOrUpdateProduct(product);
        final cursor = DateTime.utc(2026, 2, 4, 5, 6, 7);
        final stateBefore = await SyncDeviceStateStore.save(
          store.runtime.identity,
          SyncDeviceStateStore.load(store.runtime.identity).copyWith(
            activeTransport: 'direct',
            lastAppliedSequence: 23,
            lastAckSequence: 23,
            directLastAppliedHostCursor: cursor,
            directLastAckCursor: cursor,
            directLastAppliedSequence: 23,
            directLastAckSequence: 23,
            lastSyncTransport: 'direct',
          ),
        );
        await LocalDatabaseService.flushPendingWrites();

        final snapshotProduct =
            product.copyWith(name: 'Host snapshot product after apply');
        await store.catalog.addOrUpdateProduct(snapshotProduct);
        final snapshotChunks = await store.sync.exportSnapshotChunks(
          kind: 'full_store',
        );
        expect(snapshotChunks, isNotEmpty);
        await store.catalog.addOrUpdateProduct(product);
        await LocalDatabaseService.flushPendingWrites();
        peer.replaceChunks(snapshotChunks);

        Future<List<Map<String, Object?>>> rows(String table) async =>
            (await db.customSelect('SELECT * FROM $table').get())
                .map((row) => row.data)
                .toList(growable: false);

        final productsBefore = await rows('products');
        final syncEventsBefore = await rows('sync_events');
        final pendingChangesBefore = await rows('pending_sync_changes');
        final syncQueueBefore = await rows('sync_queue');
        final identityBeforeRows = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).getSingle();
        final stateRowBefore = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'host_authoritative_sync_device_state_v1'",
        ).getSingle();
        final stateMirrorBefore = await db.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'host_authoritative_sync_device_state_v1'",
        ).getSingle();
        final productPayloadBefore = jsonDecode(
          (await db.customSelect(
            'SELECT payload_json FROM products WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(product.id)],
          ).getSingle()).read<String>('payload_json'),
        ) as Map<String, dynamic>;
        final runtimeIdentityBefore = store.runtime.identity.toJson();
        const trigger = 'r17_a05_sys006_abort_post_import_sync_state';
        await db.customStatement('''
          CREATE TRIGGER $trigger BEFORE INSERT ON settings
          WHEN NEW.key = 'host_authoritative_sync_device_state_v1'
          BEGIN SELECT RAISE(ABORT, 'injected post-import transport cursor commit failure'); END
        ''');

        final result = await DirectClientSyncService(store, session)
            .rebuildFromHostSnapshot();
        await LocalDatabaseService.flushPendingWrites();

        final productsAfter = await rows('products');
        final syncEventsAfter = await rows('sync_events');
        final pendingChangesAfter = await rows('pending_sync_changes');
        final syncQueueAfter = await rows('sync_queue');
        final identityAfterRow = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).getSingle();
        final stateRowAfter = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'host_authoritative_sync_device_state_v1'",
        ).getSingle();
        final stateMirrorAfter = await db.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'host_authoritative_sync_device_state_v1'",
        ).getSingle();
        final stateAfter = SyncDeviceStateStore.load(store.runtime.identity);
        final productPayloadAfter = jsonDecode(
          (await db.customSelect(
            'SELECT payload_json FROM products WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(product.id)],
          ).getSingle()).read<String>('payload_json'),
        ) as Map<String, dynamic>;
        expect(result.ok, isFalse);
        expect(result.message, contains('injected post-import transport cursor commit failure'));
        expect(result.error.code, UnifiedSyncErrorCode.snapshotUnavailable);
        expect(peer.requests.map((item) => item['requestKind']), <String>[
          'direct_client_snapshot_manifest',
          ...List<String>.generate(
            snapshotChunks.length,
            (_) => 'direct_client_snapshot_chunk',
          ),
        ]);
        expect(peer.requests.any((item) => item['requestKind'] == 'direct_client_ack'),
            isFalse);
        expect(runtimeIdentityBefore['storeId'], store.runtime.identity.storeId);
        expect(productPayloadBefore['name'], 'Client product before rebuild');
        expect(productPayloadAfter['name'], 'Host snapshot product after apply');
        expect(store.catalog.productById(product.id)?.name,
            'Host snapshot product after apply');
        final identityBeforeJson = jsonDecode(
          identityBeforeRows.read<String>('value'),
        ) as Map<String, dynamic>;
        final identityAfterJson = jsonDecode(
          identityAfterRow.read<String>('value'),
        ) as Map<String, dynamic>;
        for (final key in <String>[
          'storeId',
          'branchId',
          'deviceId',
          'deviceRole',
          'hostDeviceId',
          'deviceToken',
        ]) {
          expect(identityAfterJson[key], identityBeforeJson[key]);
        }
        expect(productsAfter, isNot(productsBefore));
        expect(syncEventsAfter, syncEventsBefore);
        expect(pendingChangesAfter, pendingChangesBefore);
        expect(syncQueueAfter, syncQueueBefore);
        expect(stateAfter.toJson(), stateBefore.toJson());
        expect(stateAfter.directLastAppliedSequence, 23);
        expect(stateAfter.directLastAckSequence, 23);
        expect(stateAfter.directLastAppliedHostCursor, cursor);
        expect(
          stateRowAfter.read<String>('value'),
          stateRowBefore.read<String>('value'),
        );
        expect(
          stateMirrorAfter.read<String>('value'),
          stateMirrorBefore.read<String>('value'),
        );
      } finally {
        await session.close();
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'AUD-T01C-R17-A05-W2-SYS006-REV-01 failed Host ACK leaves the Client snapshot and local cursor applied without peer acknowledgement',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys006-ack-failure-',
      );
      final db = VentioDriftDatabase(
        NativeDatabase(
          File('${directory.path}${Platform.pathSeparator}client.sqlite'),
        ),
      );
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2-ACK-FAILURE',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-CLIENT',
        branchId: 'BR-R17-A05-CLIENT',
        deviceId: 'DV-R17-A05-W2-ACK-FAILURE',
        hostDeviceId: 'DV-R17-A05-HOST',
        deviceName: 'R17 A05 ACK failure client',
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        activeSyncTransport: 'direct',
        deviceToken: 'r17-a05-ack-client-token',
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(identity.toJson()),
      );
      await LocalDatabaseService.flushPendingWrites();
      final store = AppStore();
      await store.runtime.initialize();
      final cursor = DateTime.utc(2026, 2, 5, 6, 7, 8);
      final stateBefore = await SyncDeviceStateStore.save(
        store.runtime.identity,
        SyncDeviceStateStore.load(store.runtime.identity).copyWith(
          activeTransport: 'direct',
          lastAppliedSequence: 3,
          lastAckSequence: 3,
          directLastAppliedHostCursor: cursor,
          directLastAckCursor: cursor,
          directLastAppliedSequence: 3,
          directLastAckSequence: 3,
          lastSyncTransport: 'direct',
        ),
      );
      DirectPeerRequestSession? session;
      try {
        final product = Product(
          id: 'R17-A05-SYS006-ACK-PRODUCT',
          name: 'Client value before ACK failure',
          code: 'R17-A05-SYS006-ACK',
          price: 47,
          cost: 16,
          stock: 10,
          category: 'R17 ACK reversal witness',
        );
        await store.catalog.addOrUpdateProduct(product);
        final remoteProduct =
            product.copyWith(name: 'Host value applied before ACK');
        await store.catalog.addOrUpdateProduct(remoteProduct);
        final chunks = await store.sync.exportSnapshotChunks(kind: 'full_store');
        expect(chunks, isNotEmpty);
        final snapshotPayload = store.sync.snapshotPayloadFromChunks(chunks);
        final expectedCursor = store.sync.snapshotGeneratedAtFromJson(
          jsonEncode(snapshotPayload),
        );
        final snapshotSequence = store.sync.snapshotGeneratedSequenceFromJson(
          jsonEncode(snapshotPayload),
        );
        await store.catalog.addOrUpdateProduct(product);
        await LocalDatabaseService.flushPendingWrites();
        final peer = _FailAfterSnapshotAckPeer(chunks);
        final ackSession = DirectPeerRequestSession(peer);
        session = ackSession;

        final productBefore = jsonDecode(
          (await db.customSelect(
            'SELECT payload_json FROM products WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(product.id)],
          ).getSingle()).read<String>('payload_json'),
        ) as Map<String, dynamic>;
        final stateBeforeRows = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'host_authoritative_sync_device_state_v1'",
        ).getSingle();
        final hostAckHistoryBefore = List<String>.of(peer.hostAckHistory);

        final result = await DirectClientSyncService(store, ackSession)
            .rebuildFromHostSnapshot();
        await LocalDatabaseService.flushPendingWrites();

        final productAfter = jsonDecode(
          (await db.customSelect(
            'SELECT payload_json FROM products WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(product.id)],
          ).getSingle()).read<String>('payload_json'),
        ) as Map<String, dynamic>;
        final stateAfter = SyncDeviceStateStore.load(store.runtime.identity);
        final stateAfterRow = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'host_authoritative_sync_device_state_v1'",
        ).getSingle();
        expect(result.ok, isFalse);
        expect(result.message, contains('injected Host ACK transport failure'));
        expect(result.error.code, UnifiedSyncErrorCode.snapshotUnavailable);
        expect(peer.requests.map((item) => item['requestKind']).last,
            'direct_client_ack');
        expect(peer.ackAttemptPayloads, hasLength(1));
        expect(peer.hostAckHistory, hostAckHistoryBefore);
        expect(productBefore['name'], 'Client value before ACK failure');
        expect(productAfter['name'], 'Host value applied before ACK');
        expect(store.catalog.productById(product.id)?.name,
            'Host value applied before ACK');
        expect(stateAfterRow.read<String>('value'), isNot(stateBeforeRows.read<String>('value')));
        expect(stateAfter.directLastAppliedHostCursor, expectedCursor);
        expect(stateAfter.directLastAppliedSequence,
            snapshotSequence > 3 ? snapshotSequence : 3);
        expect(stateAfter.directLastAckCursor, expectedCursor);
        expect(stateAfter.directLastAckSequence,
            snapshotSequence > 3 ? snapshotSequence : 3);
        expect(stateBefore.directLastAckSequence, 3);
        expect(peer.ackAttemptPayloads.single['ackSequence'],
            stateAfter.directLastAckSequence);
      } finally {
        await session?.close();
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'AUD-T01C-R17-A05-W2-SYS007-FA-01 failed product persistence exposes reset identity and runtime preimage split',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys007-reset-failure-',
      );
      final db = VentioDriftDatabase(
        NativeDatabase(
          File('${directory.path}${Platform.pathSeparator}reset.sqlite'),
        ),
      );
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2-RESET',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-RESET',
        branchId: 'BR-R17-A05-RESET',
        deviceId: 'DV-R17-A05-W2-RESET',
        deviceName: 'R17 A05 reset fixture',
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(identity.toJson()),
      );
      await LocalDatabaseService.setString(
        'direct_last_pull_cursor',
        '2026-02-06T07:08:09.000Z',
      );
      await LocalDatabaseService.setString(
        'lan_sync_settings_v2',
        '{"host":"previous-lan-host"}',
      );
      await LocalDatabaseService.flushPendingWrites();
      final store = AppStore();
      await store.runtime.initialize();
      try {
        final product = Product(
          id: 'R17-A05-SYS007-RESET-PRODUCT',
          name: 'Durable product before reset',
          code: 'R17-A05-SYS007',
          price: 31,
          cost: 14,
          stock: 9,
          category: 'R17 reset witness',
        );
        await store.catalog.addOrUpdateProduct(product);
        await LocalDatabaseService.flushPendingWrites();
        final identityBefore = jsonDecode(
          (await db.customSelect(
            "SELECT value FROM settings WHERE key = 'app_identity_v1'",
          ).getSingle()).read<String>('value'),
        ) as Map<String, dynamic>;
        final productBeforeRows = await db.customSelect(
          'SELECT * FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).get();
        expect(productBeforeRows, hasLength(1));
        final productBefore = productBeforeRows.single.data;
        final productMirrorBefore = await db.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'products_v4'",
        ).getSingle();
        expect(
          LocalDatabaseService.getString('direct_last_pull_cursor'),
          '2026-02-06T07:08:09.000Z',
        );
        expect(LocalDatabaseService.getString('lan_sync_settings_v2'),
            '{"host":"previous-lan-host"}');
        const trigger = 'r17_a05_sys007_abort_reset_product_write';
        await db.customStatement('''
          CREATE TRIGGER $trigger BEFORE UPDATE ON products
          WHEN OLD.id = '${product.id}'
          BEGIN SELECT RAISE(ABORT, 'injected reset products_v4 write failure'); END
        ''');

        Object? failure;
        try {
          await store.recovery.factoryResetLocalDevice(enforcePermission: false);
        } catch (error) {
          failure = error;
        }
        await LocalDatabaseService.flushPendingWrites();

        final identityAfter = jsonDecode(
          (await db.customSelect(
            "SELECT value FROM settings WHERE key = 'app_identity_v1'",
          ).getSingle()).read<String>('value'),
        ) as Map<String, dynamic>;
        final productAfterRows = await db.customSelect(
          'SELECT * FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).get();
        final productMirrorAfter = await db.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'products_v4'",
        ).getSingle();
        final deviceIdAfterRows = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'sync_device_id_v1'",
        ).get();
        final pullCursorAfterRows = await db.customSelect(
          "SELECT key FROM settings WHERE key = 'direct_last_pull_cursor'",
        ).get();
        final lanSettingsAfterRows = await db.customSelect(
          "SELECT key FROM settings WHERE key = 'lan_sync_settings_v2'",
        ).get();
        expect(failure, isNotNull);
        expect(failure.toString(), contains('injected reset products_v4 write failure'));
        expect(store.catalog.products, isEmpty);
        expect(store.runtime.identity.deviceId, isNot(identity['deviceId']));
        expect(store.runtime.identity.deviceRole, DeviceRole.standalone);
        expect(identityAfter['deviceId'], store.runtime.identity.deviceId);
        expect(identityAfter['deviceId'], isNot(identityBefore['deviceId']));
        expect(productAfterRows, hasLength(1));
        expect(productAfterRows.single.data, productBefore);
        expect(
          productMirrorAfter.read<String>('value'),
          productMirrorBefore.read<String>('value'),
        );
        expect(deviceIdAfterRows, hasLength(1));
        expect(deviceIdAfterRows.single.read<String>('value'),
            store.runtime.identity.deviceId);
        expect(pullCursorAfterRows, isEmpty);
        expect(lanSettingsAfterRows, isEmpty);
        expect(identityAfter['deviceRole'], DeviceRole.standalone.name);
      } finally {
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
        await directory.delete(recursive: true);
      }
    },
  );

  test(
    'AUD-T01C-R17-A05-W2-SYS007-RETRY-01 repeated factory reset creates two new device identities and two audit records',
    () async {
      final directory = await Directory.systemTemp.createTemp(
        'audit-r17-a05-sys007-reset-retry-',
      );
      final db = VentioDriftDatabase(
        NativeDatabase(
          File('${directory.path}${Platform.pathSeparator}reset.sqlite'),
        ),
      );
      await db.initializeFoundation();
      await LocalDatabaseService.useSqliteDatabaseForTesting(db);
      final identity = AppIdentity.defaults(
        deviceId: 'DV-R17-A05-W2-RESET-RETRY',
        platform: AppPlatformType.windows,
      ).copyWith(
        storeId: 'ST-R17-A05-RESET-RETRY',
        branchId: 'BR-R17-A05-RESET-RETRY',
        deviceId: 'DV-R17-A05-W2-RESET-RETRY',
        deviceName: 'R17 A05 reset replay fixture',
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(identity.toJson()),
      );
      await LocalDatabaseService.flushPendingWrites();
      final store = AppStore();
      await store.runtime.initialize();
      try {
        final product = Product(
          id: 'R17-A05-SYS007-REPLAY-PRODUCT',
          name: 'Product removed by reset',
          code: 'R17-A05-RESET-REPLAY',
          price: 22,
          cost: 8,
          stock: 5,
          category: 'R17 reset replay witness',
        );
        await store.catalog.addOrUpdateProduct(product);
        await LocalDatabaseService.flushPendingWrites();
        final auditCountBefore = (await db.customSelect(
          "SELECT COUNT(*) AS total FROM audit_logs WHERE action = 'factory_reset_started'",
        ).getSingle()).read<int>('total');

        await store.recovery.factoryResetLocalDevice(enforcePermission: false);
        final firstDeviceId = store.runtime.identity.deviceId;
        final firstResetIdentity = store.runtime.identity.toJson();
        final productAfterFirstRows = await db.customSelect(
          'SELECT * FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).get();
        final auditRowsAfterFirst = await db.customSelect(
          "SELECT id FROM audit_logs WHERE action = 'factory_reset_started' ORDER BY rowid",
        ).get();

        await store.recovery.factoryResetLocalDevice(enforcePermission: false);
        await LocalDatabaseService.flushPendingWrites();
        final secondDeviceId = store.runtime.identity.deviceId;
        final resetIdentityRows = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).getSingle();
        final deviceIdRows = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'sync_device_id_v1'",
        ).getSingle();
        final productAfterSecondRows = await db.customSelect(
          'SELECT * FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).get();
        final auditRowsAfterSecond = await db.customSelect(
          "SELECT id, entity_id FROM audit_logs WHERE action = 'factory_reset_started' ORDER BY rowid",
        ).get();
        final auditCountAfter = (await db.customSelect(
          "SELECT COUNT(*) AS total FROM audit_logs WHERE action = 'factory_reset_started'",
        ).getSingle()).read<int>('total');

        expect(firstDeviceId, isNot(identity.deviceId));
        expect(secondDeviceId, isNot(firstDeviceId));
        expect(firstResetIdentity['deviceId'], firstDeviceId);
        expect(store.runtime.identity.deviceId, secondDeviceId);
        expect(store.runtime.identity.deviceRole, DeviceRole.standalone);
        expect(store.catalog.products, isEmpty);
        expect(productAfterFirstRows, hasLength(1));
        expect(productAfterSecondRows, hasLength(1));
        expect(
          productAfterSecondRows.single.read<String>('deleted_at'),
          isNotEmpty,
        );
        expect(auditRowsAfterFirst.length - auditCountBefore, 1);
        expect(auditRowsAfterSecond.length, auditCountAfter);
        expect(auditCountAfter - auditCountBefore, 2);
        expect(auditRowsAfterSecond, hasLength(auditCountAfter));
        expect(
          auditRowsAfterSecond.last.read<String>('id'),
          isNot(auditRowsAfterSecond.first.read<String>('id')),
        );
        final durableIdentity = jsonDecode(
          resetIdentityRows.read<String>('value'),
        ) as Map<String, dynamic>;
        expect(durableIdentity['deviceId'], secondDeviceId);
        expect(deviceIdRows.read<String>('value'), secondDeviceId);
      } finally {
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
        await directory.delete(recursive: true);
      }
    },
  );
}

class _RejectFirstSnapshotChunkPeer implements SecurePeerSession {
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  final requests = <Map<String, dynamic>>[];
  final rejectedStatusCodes = <int>[];

  @override
  String get transportType => 'direct';

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    if (type != 'direct_request') return;
    requests.add(Map<String, dynamic>.from(payload));
    final kind = (payload['requestKind'] ?? '').toString();
    if (kind == 'direct_client_snapshot_manifest') {
      _messages.add(<String, dynamic>{
        'type': 'direct_response',
        'requestId': payload['requestId'],
        'ok': true,
        'totalChunks': 1,
      });
    } else if (kind == 'direct_client_snapshot_chunk') {
      rejectedStatusCodes.add(503);
      _messages.add(<String, dynamic>{
        'type': 'direct_response',
        'requestId': payload['requestId'],
        'ok': false,
        'statusCode': 503,
        'error': 'Host snapshot chunk returned HTTP 503.',
      });
    }
  }

  @override
  Future<void> close() => _messages.close();
}

class _ProvideSnapshotChunksPeer implements SecurePeerSession {
  _ProvideSnapshotChunksPeer(this._chunks);

  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  List<Map<String, dynamic>> _chunks;
  final requests = <Map<String, dynamic>>[];

  void replaceChunks(List<Map<String, dynamic>> chunks) {
    _chunks = chunks;
  }

  @override
  String get transportType => 'direct';

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    if (type != 'direct_request') return;
    requests.add(Map<String, dynamic>.from(payload));
    final kind = (payload['requestKind'] ?? '').toString();
    final response = <String, dynamic>{
      'type': 'direct_response',
      'requestId': payload['requestId'],
      'ok': true,
    };
    if (kind == 'direct_client_snapshot_manifest') {
      response['totalChunks'] = _chunks.length;
    } else if (kind == 'direct_client_snapshot_chunk') {
      final index = (payload['index'] as num).toInt();
      response['chunk'] = _chunks[index];
    } else if (kind == 'direct_client_ack') {
      response['acknowledged'] = true;
    }
    _messages.add(response);
  }

  @override
  Future<void> close() => _messages.close();
}

class _FailAfterSnapshotAckPeer implements SecurePeerSession {
  _FailAfterSnapshotAckPeer(this._chunks);

  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  final List<Map<String, dynamic>> _chunks;
  final requests = <Map<String, dynamic>>[];
  final ackAttemptPayloads = <Map<String, dynamic>>[];
  final hostAckHistory = <String>['preexisting-host-ack'];

  @override
  String get transportType => 'direct';

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    if (type != 'direct_request') return;
    final request = Map<String, dynamic>.from(payload);
    requests.add(request);
    final kind = (payload['requestKind'] ?? '').toString();
    if (kind == 'direct_client_ack') {
      ackAttemptPayloads.add(request);
      throw StateError('injected Host ACK transport failure');
    }
    final response = <String, dynamic>{
      'type': 'direct_response',
      'requestId': payload['requestId'],
      'ok': true,
    };
    if (kind == 'direct_client_snapshot_manifest') {
      response['totalChunks'] = _chunks.length;
    } else if (kind == 'direct_client_snapshot_chunk') {
      final index = (payload['index'] as num).toInt();
      response['chunk'] = _chunks[index];
    }
    _messages.add(response);
  }

  @override
  Future<void> close() => _messages.close();
}
