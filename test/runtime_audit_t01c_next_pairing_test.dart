import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_peer_pairing_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/lan_sync_service.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('SYS-013 LAN pairing state survives an independent Client reopen',
      () async {
    final host = await M03Fixture.open(role: DeviceRole.host);
    final hostIdentity = host.store.runtime.identity;
    const markerId = 't01c-a04-lan-reopen-marker';
    await host.store.catalog.addOrUpdateProduct(Product(
      id: markerId,
      name: 'T01C LAN pairing reopen marker',
      code: 'T01C-A04-LAN-REOPEN',
      price: 57,
      cost: 23,
      stock: 4,
      category: 'T01C pairing snapshot',
      storeId: hostIdentity.storeId,
      branchId: hostIdentity.branchId,
    ));
    final snapshot = await host.store.recovery
        .exportUnifiedSnapshotEnvelope(kind: 'full_store');
    expect(snapshot, isNotNull);
    await host.close();

    final file = File(
      '${Directory.systemTemp.path}/t01c_a04_pairing_${DateTime.now().microsecondsSinceEpoch}.sqlite',
    );
    final client = await M03Fixture.open(
      file: file,
      role: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    final chunks = snapshot!['snapshotChunks'] as List<dynamic>;
    const code = 'T01C-A04-LAN-PAIR';
    const token = 't01c-a04-lan-client-token';
    var claimRequests = 0;
    var authorizedSnapshotReads = 0;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    server.listen((request) async {
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path == '/pairing/claim') {
        final body = jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>;
        if (body['code'] != code ||
            body['deviceId'] != client.store.runtime.identity.deviceId ||
            claimRequests != 0) {
          request.response.statusCode = HttpStatus.unauthorized;
          request.response.write('{"ok":false}');
        } else {
          claimRequests++;
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': hostIdentity.storeId,
            'branchId': hostIdentity.branchId,
            'hostDeviceId': hostIdentity.deviceId,
            'deviceToken': token,
          }));
        }
      } else if (request.uri.path == '/snapshot/manifest' ||
          request.uri.path == '/snapshot/chunk') {
        if (request.headers.value('x-device-id') !=
                client.store.runtime.identity.deviceId ||
            request.headers.value('x-device-token') != token) {
          request.response.statusCode = HttpStatus.unauthorized;
          request.response.write('{"error":"unauthorized"}');
        } else {
          authorizedSnapshotReads++;
          if (request.uri.path == '/snapshot/manifest') {
            request.response.write(jsonEncode(<String, Object?>{
              'snapshotManifest': snapshot['snapshotManifest'],
              'totalChunks': snapshot['totalChunks'],
              'snapshotFormat': snapshot['snapshotFormat'],
              'snapshotVersion': snapshot['snapshotVersion'],
              'snapshotKind': snapshot['snapshotKind'],
              'syncGeneratedAt': snapshot['syncGeneratedAt'],
              'syncGeneratedSequence': snapshot['syncGeneratedSequence'],
              'hostSnapshotGeneration': snapshot['hostSnapshotGeneration'],
              'snapshotGeneration': snapshot['snapshotGeneration'],
              'hostRestoreCommandId': snapshot['hostRestoreCommandId'],
              'restoreCommandId': snapshot['restoreCommandId'],
            }));
          } else {
            final ordinal = int.parse(request.uri.queryParameters['ordinal']!);
            request.response.write(jsonEncode(<String, Object?>{
              'chunk': chunks[ordinal],
              'ordinal': ordinal,
              'totalChunks': chunks.length,
            }));
          }
        }
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write('{"error":"not found"}');
      }
      await request.response.close();
    });
    addTearDown(() => server.close(force: true));

    final result = await LanSyncService(client.store).claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: code,
    );
    expect(result.ok, isTrue);
    expect(claimRequests, 1);
    expect(authorizedSnapshotReads, chunks.length + 1);
    expect(client.store.runtime.identity.hostDeviceId, hostIdentity.deviceId);
    expect(client.store.catalog.productById(markerId)?.name,
        'T01C LAN pairing reopen marker');

    await client.close();
    final reopened = await M03Fixture.open(
      file: file,
      role: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    addTearDown(reopened.close);
    expect(reopened.store.runtime.identity.deviceToken, token);
    expect(reopened.store.runtime.identity.hostDeviceId, hostIdentity.deviceId);
    expect(reopened.store.catalog.productById(markerId)?.name,
        'T01C LAN pairing reopen marker');
    final durableProduct = await reopened.database.customSelect(
      'SELECT payload_json FROM products WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(markerId)],
    ).getSingleOrNull();
    expect(durableProduct, isNotNull);
    expect(
      (jsonDecode(durableProduct!.read<String>('payload_json'))
          as Map<String, dynamic>)['name'],
      'T01C LAN pairing reopen marker',
    );
  });

  test('SYS-022 reuses one eligible generation intent and starts fresh on new intent',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.host,
      syncMode: SyncMode.directConnected,
    );
    addTearDown(fixture.close);
    final identity = fixture.store.runtime.identity;
    final requests = <Map<String, dynamic>>[];
    final eligibleCodes = <String, String>{};
    final service = DirectPeerPairingService(
      fixture.store,
      client: MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        requests.add(body);
        final requestId = body['requestId'] as String;
        final code = eligibleCodes.putIfAbsent(
          requestId,
          () => 'T01C${eligibleCodes.length.toString().padLeft(12, '0')}',
        );
        return http.Response(jsonEncode(<String, Object?>{
          'ok': true,
          'code': code,
          'storeId': identity.storeId,
          'branchId': identity.branchId,
          'hostDeviceId': identity.deviceId,
          'transport': 'direct',
          'expiresAt': DateTime.utc(2032).toIso8601String(),
        }), 200, headers: const {'content-type': 'application/json'});
      }),
    );
    addTearDown(service.dispose);
    const settings = DirectSyncSettings(
      apiBaseUrl: 'https://sync.example.test',
      peerDeviceId: '',
      setupComplete: true,
    );

    final first = await service.createPairingCode(
      settings,
      requestId: 'intent-retry-1',
    );
    final retry = await service.createPairingCode(
      settings,
      requestId: 'intent-retry-1',
    );
    final fresh = await service.createPairingCode(
      settings,
      requestId: 'intent-new-2',
    );
    expect(first.ok, isTrue);
    expect(retry.ok, isTrue);
    expect(fresh.ok, isTrue);
    expect(requests, hasLength(3));
    expect(requests.map((body) => body['requestId']).toList(),
        ['intent-retry-1', 'intent-retry-1', 'intent-new-2']);
    expect(first.code, retry.code);
    expect(fresh.code, isNot(first.code));
    expect(requests.map((body) => body['storeId']).toSet(), {identity.storeId});
    expect(requests.map((body) => body['hostDeviceId']).toSet(),
        {identity.deviceId});
  });

  test('SYS-014 Direct claim reaches the authorized pairing service boundary',
      () async {
    final fixture = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    addTearDown(fixture.close);
    final current = fixture.store.runtime.identity;
    final requests = <http.Request>[];
    final service = DirectPeerPairingService(
      fixture.store,
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(jsonEncode(<String, Object?>{
          'ok': true,
          'storeId': current.storeId,
          'branchId': current.branchId,
          'hostDeviceId': 't01c-a04-direct-host',
          'deviceToken': 't01c-a04-direct-token',
          'transport': 'direct',
        }), 200, headers: const {'content-type': 'application/json'});
      }),
    );
    addTearDown(service.dispose);
    final adapter = DirectSyncTransportAdapter(
      fixture.store,
      settings: const DirectSyncSettings(
        apiBaseUrl: 'https://sync.example.test',
        peerDeviceId: '',
        setupComplete: false,
      ),
      pairingService: service,
    );

    final result = await adapter.claimPairingCode('T01C-A04-DIRECT-CODE');

    expect(result.ok, isTrue);
    expect(result.contract?.snapshotAvailable, isFalse);
    expect(requests, hasLength(1));
    expect(requests.single.url.path, '/api/sync/pairing/claim');
    final body = jsonDecode(requests.single.body) as Map<String, dynamic>;
    expect(body['deviceId'], current.deviceId);
    expect(body['code'], 'T01C-A04-DIRECT-CODE');
    expect(result.identity?.deviceToken, 't01c-a04-direct-token');
    expect(result.identity?.hostDeviceId, 't01c-a04-direct-host');
    expect(fixture.store.runtime.identity.syncMode, SyncMode.directConnected);
  });

  test('SYS-014 permission route uses a fresh unconfigured Client identity', () {
    final source = File(
      'test/runtime_audit_r17_a04_w2_sys014_pairing_permission_test.dart',
    ).readAsStringSync();
    expect(source, contains('M03Fixture.open(role: DeviceRole.client)'));
    expect(source, contains('AppPermission.syncView'));
    expect(source, contains('AppPermission.syncManage'));
    expect(source, contains('identityBefore'));
    expect(source, contains('directBefore'));
  });

  test('Direct pairing generation uses the supported API and request receipt', () {
    final actions = File(
      'lib/features/settings/settings_page_sync_pairing_actions.dart',
    ).readAsStringSync();
    final createStart = actions.indexOf('Future<void> _createDirectPairingCode()');
    final createEnd = actions.indexOf('Future<void> _clearInvalidPendingChanges()');
    final create = actions.substring(createStart, createEnd);
    final endpoint = File('server_api/sync/pairing/create.js').readAsStringSync();
    final adapter = File(
      'lib/core/sync_unified/direct_sync_transport_adapter.dart',
    ).readAsStringSync();
    expect(create, contains('_directPairingRequestIdStorageKey'));
    expect(create, contains('createPairingCode('));
    expect(create, contains('requestId: requestId'));
    expect(create, contains('deleteString(_directPairingRequestIdStorageKey)'));
    expect(endpoint, contains('idx_device_pairing_codes_request'));
    expect(endpoint, contains('Pairing generation intent is no longer eligible'));
    expect(endpoint, contains('on conflict (store_id, branch_id, host_device_id, transport, request_id) do nothing'));
    expect(adapter, contains('_pairing.claimPairingCode('));
    expect(adapter, contains('UnifiedPairingClaimContract('));
  });
}
