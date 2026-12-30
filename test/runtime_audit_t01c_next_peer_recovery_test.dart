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
  TestWidgetsFlutterBinding.ensureInitialized();
  test(
    'SYS-005.retry_idempotency: claim handler reads durable device receipt before role demotion and returns its token',
    () async {
      final source =
          await File('server_api/sync/recovery/claim.js').readAsString();
      final receiptLookup = source.indexOf(
        'select device_token, role, revoked, suspended, wipe_pending',
      );
      final storeScope = source.indexOf(
        'where store_id = \${storeId} and branch_id = \${branchId}',
        receiptLookup,
      );
      final deviceScope = source.indexOf(
        'and device_id = \${deviceId}',
        storeScope,
      );
      final replayGate = source.indexOf('if (acceptedReplay)', deviceScope);
      final replayToken = source.indexOf(
        'deviceToken: String(existingClaim.device_token)',
        replayGate,
      );
      final replayResponseFlag = source.indexOf('replayed: true', replayToken);
      final roleDemotion = source.indexOf(
        "set role = case when role = 'host' then 'client' else role end",
        replayGate,
      );
      final deviceUpsert = source.indexOf('insert into store_devices', replayGate);

      expect(receiptLookup, isNonNegative);
      expect(storeScope, greaterThan(receiptLookup));
      expect(deviceScope, greaterThan(storeScope));
      expect(replayGate, greaterThan(deviceScope));
      expect(replayToken, greaterThan(replayGate));
      expect(replayResponseFlag, greaterThan(replayToken));
      expect(roleDemotion, greaterThan(replayGate));
      expect(deviceUpsert, greaterThan(replayGate));
      expect(replayToken, lessThan(roleDemotion));
      expect(replayToken, lessThan(deviceUpsert));
      // Static source review only. This does not execute SQL or establish that
      // a remote Client received, durably applied, or ACKed the Host snapshot.
      // Execution remains NOT_RUN.
    },
  );
  test(
    'SYS-005.failure_atomicity: failed post-claim manifest preserves the local identity and business preimage',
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
        expect(identityAfter, identityBefore);
        expect(identityAfter['branchId'], 'BR-R17-A05-OLD');
        expect(identityAfter['syncMode'], SyncMode.localOnly.name);
        expect(store.runtime.identity.toJson(), runtimeIdentityBefore);
        expect(store.runtime.identity.syncMode, SyncMode.localOnly);
        // A stable server claim replay and a matching Host ACK are not modeled
        // by this controlled relay; this test covers the local failure preimage
        // only. Execution remains NOT_RUN.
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

}
