// T02 targeted integration: e7211f0340f5986063ae641c21d079256cc8f5ce
// Original witness: test/runtime_audit_t01c_next_backup_restore_publication_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'dart:async';
import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/core/sync_unified/sync_unified.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/features/settings/settings_page.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _R18ControlledRestorePeer implements SecurePeerSession {
  _R18ControlledRestorePeer({
    required this.manifest,
    required this.chunks,
    this.onAcknowledgement,
  });

  final Map<String, dynamic> manifest;
  final List<Map<String, dynamic>> chunks;
  final Future<void> Function()? onAcknowledgement;
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  final requests = <Map<String, dynamic>>[];
  final acknowledgements = <Map<String, dynamic>>[];

  @override
  String get transportType => 'r18-restore-controlled-peer';

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    if (type != 'direct_request') {
      throw StateError('Unexpected R18 restore peer frame: $type');
    }
    requests.add(Map<String, dynamic>.from(payload));
    final kind = payload['requestKind']?.toString() ?? '';
    late final Map<String, dynamic> response;
    switch (kind) {
      case 'direct_client_snapshot_manifest':
        response = manifest;
        break;
      case 'direct_client_snapshot_chunk':
        final index = (payload['index'] as num).toInt();
        response = <String, dynamic>{
          'index': index,
          'totalChunks': chunks.length,
          'chunk': chunks[index],
        };
        break;
      case 'direct_client_ack':
        await onAcknowledgement?.call();
        acknowledgements.add(Map<String, dynamic>.from(payload));
        response = const <String, dynamic>{'accepted': true};
        break;
      default:
        throw StateError('Unexpected R18 restore request kind: $kind');
    }
    _messages.add(<String, dynamic>{
      'type': 'direct_response',
      'requestId': payload['requestId'],
      'ok': true,
      ...response,
    });
  }

  @override
  Future<void> close() => _messages.close();
}

Future<void> _authorizeMerge(M03Fixture fixture) async {
  expect(
    await fixture.store.security.authorizeSensitiveAction(
      action: SensitiveAction.backupRestore,
      password: M03Fixture.ownerPassword,
    ),
    isTrue,
  );
}

Future<int> _eventCount(M03Fixture fixture, String customerId) async {
  final row = await fixture.database.customSelect(
    "SELECT COUNT(*) AS count FROM sync_events "
    "WHERE entity_type = 'customer' AND entity_id = ?",
    variables: <Variable<Object>>[Variable<String>(customerId)],
  ).getSingle();
  return row.read<int>('count');
}

Future<int> _queueCount(M03Fixture fixture, String customerId) async {
  final row = await fixture.database.customSelect(
    'SELECT COUNT(*) AS count FROM sync_queue q '
    'INNER JOIN sync_events e ON e.id = q.change_id '
    "WHERE e.entity_type = 'customer' AND e.entity_id = ?",
    variables: <Variable<Object>>[Variable<String>(customerId)],
  ).getSingle();
  return row.read<int>('count');
}

Future<int> _syncSequence(M03Fixture fixture) async {
  final row = await fixture.database.customSelect(
    "SELECT value FROM migration_meta WHERE key = 'sync_sequence_v1'",
  ).getSingleOrNull();
  return int.tryParse(row?.read<String>('value') ?? '') ?? 0;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();



  test(
    'R18 AUX-070.sync: restored Host chunks reach controlled Client persistence before ACK',
    () async {
      const productId = 'r18-a05-aux070-receiving-product';
      final host = await M03Fixture.open();
      await host.store.runtime.updateIdentityDuringSetup(
        host.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );
      final hostDeviceId = host.store.runtime.identity.deviceId;
      await host.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          code: 'R18-A05-AUX070-RECEIVER',
          name: 'Archived restore value',
          price: 47,
          cost: 29,
          stock: 0,
          category: 'R18 controlled receive witness',
        ),
      );
      final backup = await host.store.recovery.exportBackupJson();
      await host.store.catalog.addOrUpdateProduct(
        Product(
          id: productId,
          code: 'R18-A05-AUX070-RECEIVER',
          name: 'Live pre-restore value',
          price: 47,
          cost: 29,
          stock: 0,
          category: 'R18 controlled receive witness',
        ),
      );
      await _authorizeMerge(host);
      await host.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: const <String>{'products'},
      );
      final hostDurableProducts = await BusinessSqliteStore.readProducts(
        host.database,
      );
      expect(
        hostDurableProducts.singleWhere((product) => product.id == productId).name,
        'Archived restore value',
      );
      final hostEndpoint = DirectHostSyncEndpoint(host.store);
      final manifest = await hostEndpoint.handleRequest(
        'direct_client_snapshot_manifest',
        const <String, dynamic>{'deviceId': 'r18-controlled-client'},
      );
      final chunkCount = (manifest['totalChunks'] as num).toInt();
      final chunks = <Map<String, dynamic>>[];
      for (var index = 0; index < chunkCount; index++) {
        final response = await hostEndpoint.handleRequest(
          'direct_client_snapshot_chunk',
          <String, dynamic>{
            'deviceId': 'r18-controlled-client',
            'index': index,
          },
        );
        chunks.add(Map<String, dynamic>.from(response['chunk'] as Map));
      }
      expect(
        host.store.catalog.productById(productId)?.name,
        'Archived restore value',
      );
      final hostStoreId = host.store.runtime.identity.storeId;
      final hostBranchId = host.store.runtime.identity.branchId;
      await host.close();

      final client = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        pairedHostDeviceId: hostDeviceId,
      );
      await client.store.runtime.updateIdentityDuringSetup(
        client.store.runtime.identity.copyWith(
          hostDeviceId: hostDeviceId,
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );
      await DirectSyncSettings(
        apiBaseUrl: 'https://direct.example.invalid',
        peerDeviceId: hostDeviceId,
        setupComplete: true,
      ).save();
      final clientDeviceId = client.store.runtime.identity.deviceId;
      var durableBeforeAck = false;
      final controlledPeer = _R18ControlledRestorePeer(
        manifest: Map<String, dynamic>.from(manifest),
        chunks: chunks,
        onAcknowledgement: () async {
          final products = await BusinessSqliteStore.readProducts(
            client.database,
          );
          expect(
            products.singleWhere((product) => product.id == productId).name,
            'Archived restore value',
          );
          durableBeforeAck = true;
        },
      );
      final requestSession = DirectPeerRequestSession(controlledPeer);
      addTearDown(requestSession.close);
      final result = await DirectClientSyncService(
        client.store,
        requestSession,
      ).rebuildFromHostSnapshot();

      expect(result.ok, isTrue);
      expect(client.store.runtime.identity.storeId, hostStoreId);
      expect(client.store.runtime.identity.branchId, hostBranchId);
      expect(client.store.runtime.identity.deviceId, clientDeviceId);
      expect(client.store.runtime.identity.isClient, isTrue);
      expect(
        controlledPeer.requests.map((request) => request['requestKind']),
        <String>[
          'direct_client_snapshot_manifest',
          ...List<String>.filled(
            chunkCount,
            'direct_client_snapshot_chunk',
          ),
          'direct_client_ack',
        ],
      );
      expect(
        controlledPeer.requests.map((request) => request['requestId']).toSet(),
        hasLength(chunkCount + 2),
      );
      expect(
        controlledPeer.requests.every(
          (request) => request['deviceId'] == client.store.sync.deviceId,
        ),
        isTrue,
      );
      expect(controlledPeer.acknowledgements, hasLength(1));
      expect(durableBeforeAck, isTrue);
      final acknowledgement = controlledPeer.acknowledgements.single;
      expect(acknowledgement['deviceId'], client.store.sync.deviceId);
      expect(acknowledgement['ackSequence'], acknowledgement['appliedSequence']);
      expect(acknowledgement['appliedCursor'], acknowledgement['ackCursor']);
      expect(
        client.store.catalog.productById(productId)?.name,
        'Archived restore value',
      );
      final durableProducts = await BusinessSqliteStore.readProducts(
        client.database,
      );
      expect(
        durableProducts.singleWhere((product) => product.id == productId).name,
        'Archived restore value',
      );
    },
  );
}
