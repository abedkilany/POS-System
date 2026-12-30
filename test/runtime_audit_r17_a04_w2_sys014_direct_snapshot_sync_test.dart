import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/direct_peer_pairing_service.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/core/sync_unified/direct_sync_transport_adapter.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _SnapshotHostPeer implements SecurePeerSession {
  _SnapshotHostPeer(this.snapshot, {this.loseFirstAck = false});

  final Map<String, dynamic> snapshot;
  final bool loseFirstAck;
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  final requests = <Map<String, dynamic>>[];

  @override
  String get transportType => 'direct';

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    if (type != 'direct_request') throw StateError('unexpected frame: $type');
    requests.add(Map<String, dynamic>.from(payload));
    final requestId = payload['requestId'].toString();
    final kind = payload['requestKind'].toString();
    final chunks = snapshot['snapshotChunks'] as List<dynamic>;
    Map<String, dynamic> response;
    if (kind == 'direct_client_snapshot_manifest') {
      response = <String, dynamic>{
        'ok': true,
        'totalChunks': chunks.length,
        'jobId': chunks.first['jobId'],
        'generatedAt': snapshot['syncGeneratedAt'],
        'generatedSequence': snapshot['syncGeneratedSequence'],
        'snapshotKind': snapshot['snapshotKind'],
      };
    } else if (kind == 'direct_client_snapshot_chunk') {
      final index = (payload['index'] as num).toInt();
      response = <String, dynamic>{
        'ok': true,
        'chunk': chunks[index],
        'index': index,
        'totalChunks': chunks.length,
      };
    } else if (kind == 'direct_client_ack') {
      if (loseFirstAck &&
          requests.where((request) => request['requestKind'] == kind).length ==
              1) {
        // Model the Host durably applying the ACK before the response is lost.
        throw StateError('simulated lost ACK response');
      }
      response = <String, dynamic>{'ok': true};
    } else {
      throw StateError('unexpected peer request: $kind');
    }
    _messages.add(<String, dynamic>{
      'type': 'direct_response',
      'requestId': requestId,
      ...response,
    });
  }

  @override
  Future<void> close() async {
    await _messages.close();
  }
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('Direct adapter applies Host snapshot over peer session and ACKs receiver state',
      () async {
    final host = await M03Fixture.open(role: DeviceRole.host);
    final hostIdentity = host.store.runtime.identity;
    const productId = 'r17-a04-w2-direct-host-product';
    await host.store.catalog.addOrUpdateProduct(Product(
      id: productId,
      name: 'R17 Direct Host snapshot marker',
      code: 'R17-A04-W2-DIRECT-HOST',
      price: 53,
      cost: 21,
      stock: 8,
      category: 'R17 Direct Host snapshot',
      storeId: hostIdentity.storeId,
      branchId: hostIdentity.branchId,
    ));
    final snapshot = await host.store.recovery
        .exportUnifiedSnapshotEnvelope(kind: 'full_store');
    expect(snapshot, isNotNull);
    await host.close();

    final client = await M03Fixture.open(
      role: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    addTearDown(client.close);
    final before = client.store.runtime.identity;
    const pairingCode = 'R17-W2-DIRECT-PAIR';
    const clientToken = 'r17-w2-direct-snapshot-token';
    var claimRequests = 0;
    final pairingService = DirectPeerPairingService(
      client.store,
      client: MockClient((request) async {
        claimRequests++;
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['code'], pairingCode);
        expect(body['deviceId'], before.deviceId);
        return http.Response(jsonEncode(<String, Object?>{
          'ok': true,
          'storeId': hostIdentity.storeId,
          'branchId': hostIdentity.branchId,
          'hostDeviceId': hostIdentity.deviceId,
          'deviceToken': clientToken,
          'transport': 'direct',
        }), 200);
      }),
    );
    addTearDown(pairingService.dispose);
    final claimAdapter = DirectSyncTransportAdapter(
      client.store,
      settings: const DirectSyncSettings(
        apiBaseUrl: 'https://sync.example.test',
        peerDeviceId: '',
        setupComplete: false,
      ),
      pairingService: pairingService,
    );
    final claim = await claimAdapter.claimPairingCode(pairingCode);
    expect(claim.ok, isTrue);
    expect(claimRequests, 1);

    final peer = _SnapshotHostPeer(snapshot!, loseFirstAck: true);
    final syncAdapter = DirectSyncTransportAdapter(
      client.store,
      clientSessionFactory: () async => DirectPeerRequestSession(peer),
    );
    addTearDown(syncAdapter.stopHostIfSupported);
    await client.database.customStatement('''
      CREATE TRIGGER r17_sys006_abort_snapshot_ack_marker_insert
      BEFORE INSERT ON local_key_values
      WHEN NEW.key = 'direct_snapshot_pending_ack_v1'
      BEGIN SELECT RAISE(ABORT, 'controlled pending ACK marker failure'); END
    ''');
    await client.database.customStatement('''
      CREATE TRIGGER r17_sys006_abort_snapshot_ack_marker_update
      BEFORE UPDATE ON local_key_values
      WHEN NEW.key = 'direct_snapshot_pending_ack_v1'
      BEGIN SELECT RAISE(ABORT, 'controlled pending ACK marker failure'); END
    ''');
    final cursorStateBefore = await client.database.customSelect(
      "SELECT value FROM local_key_values WHERE key = 'host_authoritative_sync_device_state_v1'",
    ).getSingleOrNull();
    final rejectedApply = await syncAdapter.rebuildFromHostSnapshot();
    expect(rejectedApply.ok, isFalse);
    expect(client.store.catalog.productById(productId), isNull);
    final durableProductAfterRejectedApply = await client.database.customSelect(
      'SELECT id FROM products WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(productId)],
    ).getSingleOrNull();
    expect(durableProductAfterRejectedApply, isNull);
    expect(
      LocalDatabaseService.getString('direct_snapshot_pending_ack_v1'),
      isNull,
    );
    final cursorStateAfterRejectedApply = await client.database.customSelect(
      "SELECT value FROM local_key_values WHERE key = 'host_authoritative_sync_device_state_v1'",
    ).getSingleOrNull();
    expect(cursorStateAfterRejectedApply?.read<String>('value'),
        cursorStateBefore?.read<String>('value'));
    await client.database.customStatement(
      'DROP TRIGGER r17_sys006_abort_snapshot_ack_marker_insert',
    );
    await client.database.customStatement(
      'DROP TRIGGER r17_sys006_abort_snapshot_ack_marker_update',
    );
    final failedAck = await syncAdapter.rebuildFromHostSnapshot();
    expect(failedAck.ok, isFalse);
    final pendingAckRaw =
        LocalDatabaseService.getString('direct_snapshot_pending_ack_v1');
    expect(pendingAckRaw, isNotEmpty);
    final pendingAck = jsonDecode(pendingAckRaw!) as Map<String, dynamic>;
    final cursorStateAfterApply = await client.database.customSelect(
      "SELECT value FROM local_key_values WHERE key = 'host_authoritative_sync_device_state_v1'",
    ).getSingle();
    final persistedCursorState =
        jsonDecode(cursorStateAfterApply.read<String>('value'))
            as Map<String, dynamic>;
    expect(
      persistedCursorState['directLastAppliedHostCursor'],
      pendingAck['cursor'],
    );
    expect(
      persistedCursorState['directLastAppliedSequence'],
      pendingAck['sequence'],
    );
    final result = await syncAdapter.rebuildFromHostSnapshot();

    expect(result.ok, isTrue);
    expect(peer.requests.map((request) => request['requestKind']).toList(), [
      'direct_client_snapshot_manifest',
      for (var index = 0;
          index < (snapshot['snapshotChunks'] as List).length;
          index++)
        'direct_client_snapshot_chunk',
      'direct_client_snapshot_manifest',
      for (var index = 0;
          index < (snapshot['snapshotChunks'] as List).length;
          index++)
        'direct_client_snapshot_chunk',
      'direct_client_ack',
      'direct_client_ack',
    ]);
    final ack = peer.requests.last;
    expect(ack['deviceId'], before.deviceId);
    expect(ack['appliedSequence'], greaterThan(0));
    expect(ack['ackSequence'], ack['appliedSequence']);
    expect(ack['snapshotJobId'], (snapshot['snapshotChunks'] as List).first['jobId']);
    expect(LocalDatabaseService.getString('direct_snapshot_pending_ack_v1'), '');
    expect(client.store.runtime.identity.deviceToken, clientToken);
    expect(client.store.runtime.identity.hostDeviceId, hostIdentity.deviceId);
    expect(client.store.catalog.productById(productId)?.name,
        'R17 Direct Host snapshot marker');
    final persistedIdentity = jsonDecode(
      LocalDatabaseService.getString('app_identity_v1')!,
    ) as Map<String, dynamic>;
    expect(persistedIdentity['deviceToken'], clientToken);
    expect(DirectSyncSettings.load().setupComplete, isTrue);
    final durableProduct = await client.database.customSelect(
      'SELECT payload_json FROM products WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(productId)],
    ).getSingleOrNull();
    expect(durableProduct, isNotNull);
    expect(
      (jsonDecode(durableProduct!.read<String>('payload_json'))
          as Map<String, dynamic>)['name'],
      'R17 Direct Host snapshot marker',
    );
  });
}
