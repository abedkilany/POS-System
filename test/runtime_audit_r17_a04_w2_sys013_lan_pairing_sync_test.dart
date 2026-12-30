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

  test('AUD-T01C-NEXT-A04-SYS-013 pairing imports and survives receiver restart',
      () async {
    final host = await M03Fixture.open(role: DeviceRole.host);
    final hostIdentity = host.store.runtime.identity;
    const productId = 'r17-a04-w2-lan-host-product';
    await host.store.catalog.addOrUpdateProduct(Product(
      id: productId,
      name: 'R17 LAN Host snapshot marker',
      code: 'R17-A04-W2-LAN-HOST',
      price: 47,
      cost: 19,
      stock: 6,
      category: 'R17 LAN Host snapshot',
      storeId: hostIdentity.storeId,
      branchId: hostIdentity.branchId,
    ));
    final snapshot = await host.store.recovery
        .exportUnifiedSnapshotEnvelope(kind: 'full_store');
    expect(snapshot, isNotNull);
    await host.close();

    final clientFile = File(
      '${Directory.systemTemp.path}/sys013-lan-client-${DateTime.now().microsecondsSinceEpoch}.sqlite',
    );
    var client = await M03Fixture.open(
      file: clientFile,
      role: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    addTearDown(() async {
      await client.close();
      if (clientFile.existsSync()) await clientFile.delete();
    });
    final clientDeviceId = client.store.runtime.identity.deviceId;
    const pairingCode = 'R17-W2-LAN-PAIR';
    const clientToken = 'r17-w2-lan-client-token';
    final requests = <String>[];
    var claimCount = 0;
    var authorizedSnapshotRequests = 0;
    final acknowledgements = <Map<String, dynamic>>[];
    var acknowledgementAttempts = 0;
    var durableReceiverReadbackInsideAck = false;
    final hostRegisteredDevices = <String, Map<String, String>>{};
    final chunks = snapshot!['snapshotChunks'] as List<dynamic>;
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      requests.add(request.uri.path);
      request.response.headers.contentType = ContentType.json;
      if (request.uri.path == '/pairing/claim') {
        final body = jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>;
        if (body['code'] != pairingCode ||
            body['deviceId'] != clientDeviceId ||
            claimCount != 0) {
          request.response.statusCode = HttpStatus.unauthorized;
          request.response.write('{"ok":false,"error":"invalid claim"}');
        } else {
          claimCount++;
          hostRegisteredDevices[clientDeviceId] = <String, String>{
            'storeId': hostIdentity.storeId,
            'branchId': hostIdentity.branchId,
            'hostDeviceId': hostIdentity.deviceId,
            'deviceToken': clientToken,
          };
          request.response.write(jsonEncode(<String, Object?>{
            'ok': true,
            'storeId': hostIdentity.storeId,
            'branchId': hostIdentity.branchId,
            'hostDeviceId': hostIdentity.deviceId,
            'deviceId': clientDeviceId,
            'deviceToken': clientToken,
          }));
        }
      } else if (request.uri.path == '/snapshot/manifest' ||
          request.uri.path == '/snapshot/chunk') {
        if (request.headers.value('x-device-id') != clientDeviceId ||
            request.headers.value('x-device-token') != clientToken) {
          request.response.statusCode = HttpStatus.unauthorized;
          request.response.write('{"error":"unauthorized"}');
        } else {
          authorizedSnapshotRequests++;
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
      } else if (request.uri.path == '/changes/ack') {
        final body = jsonDecode(await utf8.decoder.bind(request).join())
            as Map<String, dynamic>;
        expect(request.headers.value('x-device-id'), clientDeviceId);
        expect(request.headers.value('x-device-token'), clientToken);
        expect(body['deviceId'], clientDeviceId);
        expect(body['storeId'], hostIdentity.storeId);
        expect(body['branchId'], hostIdentity.branchId);
        expect(body['lastAppliedCursor'], isA<String>());
        expect(body['lastAckCursor'], body['lastAppliedCursor']);
        expect(body['lastAppliedSequence'], greaterThan(0));
        expect(body['lastAckSequence'], body['lastAppliedSequence']);
        final identityRow = await client.database.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
        ).getSingle();
        final identityReadback =
            jsonDecode(identityRow.read<String>('value')) as Map<String, dynamic>;
        final productRow = await client.database.customSelect(
          'SELECT payload_json FROM products WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(productId)],
        ).getSingleOrNull();
        expect(identityReadback['deviceToken'], clientToken);
        expect(identityReadback['hostDeviceId'], hostIdentity.deviceId);
        expect(productRow, isNotNull);
        expect(
          (jsonDecode(productRow!.read<String>('payload_json'))
              as Map<String, dynamic>)['name'],
          'R17 LAN Host snapshot marker',
        );
        durableReceiverReadbackInsideAck = true;
        acknowledgements.add(body);
        acknowledgementAttempts += 1;
        if (acknowledgementAttempts == 1) {
          request.response.statusCode = HttpStatus.serviceUnavailable;
          request.response.write('{"ok":false,"error":"retry ack"}');
        } else {
          request.response.write('{"ok":true}');
        }
      } else {
        request.response.statusCode = HttpStatus.notFound;
        request.response.write('{"error":"not found"}');
      }
      await request.response.close();
    });

    final service = LanSyncService(client.store);
    final firstResult = await service.claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: pairingCode,
    );
    expect(firstResult.ok, isFalse);
    expect(acknowledgements, hasLength(1));
    expect(
      LocalDatabaseService.getString('lan_pairing_ack_pending_v1'),
      isNotNull,
    );
    expect(LanSyncSettings.load().setupComplete, isFalse);

    // The one-time claim is consumed and the snapshot is already durable, so
    // retry the stored Host ACK instead of claiming or importing again.
    final result = await service.claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: pairingCode,
    );

    expect(result.ok, isTrue);
    expect(LanSyncSettings.load().setupComplete, isTrue);
    expect(claimCount, 1);
    expect(acknowledgements, hasLength(2));
    expect(durableReceiverReadbackInsideAck, isTrue);
    expect(requests.last, '/changes/ack');
    expect(
      LocalDatabaseService.getString('lan_pairing_ack_pending_v1'),
      isNull,
    );
    expect(hostRegisteredDevices, hasLength(1));
    expect(hostRegisteredDevices[clientDeviceId], <String, String>{
      'storeId': hostIdentity.storeId,
      'branchId': hostIdentity.branchId,
      'hostDeviceId': hostIdentity.deviceId,
      'deviceToken': clientToken,
    });
    expect(requests.first, '/pairing/claim');
    expect(authorizedSnapshotRequests, chunks.length + 1);
    expect(client.store.runtime.identity.deviceToken, clientToken);
    expect(client.store.runtime.identity.hostDeviceId, hostIdentity.deviceId);
    expect(client.store.catalog.productById(productId)?.name,
        'R17 LAN Host snapshot marker');
    final durableProduct = await client.database.customSelect(
      'SELECT payload_json FROM products WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(productId)],
    ).getSingleOrNull();
    expect(durableProduct, isNotNull);
    expect(
      (jsonDecode(durableProduct!.read<String>('payload_json'))
          as Map<String, dynamic>)['name'],
      'R17 LAN Host snapshot marker',
    );
    final persistedIdentity = jsonDecode(
      LocalDatabaseService.getString('app_identity_v1')!,
    ) as Map<String, dynamic>;
    expect(persistedIdentity['deviceToken'], clientToken);
    expect(persistedIdentity['hostDeviceId'], hostIdentity.deviceId);

    final requestCountBeforeReplay = requests.length;
    final replay = await service.claimPairingCode(
      '127.0.0.1',
      port: server.port,
      code: pairingCode,
    );
    expect(replay.ok, isFalse);
    expect(claimCount, 1);
    expect(acknowledgements, hasLength(2));
    expect(hostRegisteredDevices, hasLength(1));
    expect(hostRegisteredDevices[clientDeviceId], <String, String>{
      'storeId': hostIdentity.storeId,
      'branchId': hostIdentity.branchId,
      'hostDeviceId': hostIdentity.deviceId,
      'deviceToken': clientToken,
    });
    expect(requests.length, requestCountBeforeReplay + 1);
    expect(requests.last, '/pairing/claim');
    expect(client.store.runtime.identity.deviceToken, clientToken);
    expect(
      jsonDecode(LocalDatabaseService.getString('app_identity_v1')!),
      persistedIdentity,
    );

    await client.close();
    client = await M03Fixture.open(
      file: clientFile,
      role: DeviceRole.client,
      syncMode: SyncMode.localOnly,
      preserveExistingIdentity: true,
    );
    // Treat the reopened fixture as an independent receiver process: the
    // imported snapshot and the claimed pairing identity must both survive
    // closing the original receiver.
    expect(client.store.runtime.identity.deviceId, clientDeviceId);
    expect(client.store.runtime.identity.deviceToken, clientToken);
    expect(client.store.runtime.identity.storeId, hostIdentity.storeId);
    expect(client.store.runtime.identity.branchId, hostIdentity.branchId);
    expect(client.store.runtime.identity.hostDeviceId, hostIdentity.deviceId);
    expect(
      client.store.catalog.productById(productId)?.name,
      'R17 LAN Host snapshot marker',
    );
    final reopenedIdentityRow = await client.database.customSelect(
      "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
    ).getSingle();
    final reopenedIdentity =
        jsonDecode(reopenedIdentityRow.read<String>('value'))
            as Map<String, dynamic>;
    expect(reopenedIdentity['deviceId'], clientDeviceId);
    expect(reopenedIdentity['deviceToken'], clientToken);
    expect(reopenedIdentity['storeId'], hostIdentity.storeId);
    expect(reopenedIdentity['branchId'], hostIdentity.branchId);
    expect(reopenedIdentity['hostDeviceId'], hostIdentity.deviceId);
    final reopenedProduct = await client.database.customSelect(
      'SELECT payload_json FROM products WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(productId)],
    ).getSingle();
    expect(
      (jsonDecode(reopenedProduct.read<String>('payload_json'))
          as Map<String, dynamic>)['name'],
      'R17 LAN Host snapshot marker',
    );
    expect(
      LocalDatabaseService.getString('lan_pairing_ack_pending_v1'),
      isNull,
    );
    final channelsSource = File(
      'lib/features/settings/settings_page_sync_channels.dart',
    ).readAsStringSync();
    expect(channelsSource, contains('(!lanConfigured'));
    final connectDialogSource = File(
      'lib/features/settings/settings_page_sync_connect_dialog.dart',
    ).readAsStringSync();
    expect(connectDialogSource, contains('if (!result.ok) throw Exception(result.message)'));
  });
}
