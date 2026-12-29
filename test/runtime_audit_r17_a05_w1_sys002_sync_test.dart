import 'dart:async';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/customer.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _ControlledInProcessPeerSession implements SecurePeerSession {
  // This scripted session consumes chunks captured from the real Host request
  // endpoint. It models an already authenticated request channel; it does not
  // perform Direct pairing, cryptographic handshake, or network transport.
  _ControlledInProcessPeerSession({
    required this.manifest,
    required this.chunks,
  });

  final Map<String, dynamic> manifest;
  final List<Map<String, dynamic>> chunks;
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  final requests = <Map<String, dynamic>>[];
  final acknowledgements = <Map<String, dynamic>>[];

  @override
  String get transportType => 'direct-controlled-in-process';

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    if (type != 'direct_request') {
      throw StateError('Unexpected SYS-002 controlled peer frame: $type');
    }
    requests.add(Map<String, dynamic>.from(payload));
    final requestKind = payload['requestKind']?.toString() ?? '';
    Map<String, dynamic> response;
    switch (requestKind) {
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
        acknowledgements.add(Map<String, dynamic>.from(payload));
        response = const <String, dynamic>{'accepted': true};
        break;
      default:
        throw StateError('Unexpected SYS-002 controlled peer request: $requestKind');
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

Product _syncProduct(String name) => Product(
      id: 'r17-a05-sys002-sync-product',
      code: 'R17-A05-SYS002-SYNC',
      name: name,
      price: 43,
      cost: 24,
      stock: 0,
      category: 'R17 protocol witness',
    );

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'SYS-002.sync: selected restore is served through Host snapshot requests and applied durably before ACK',
    () async {
      final root = await Directory.systemTemp.createTemp(
        'r17_a05_sys002_sync_',
      );
      addTearDown(() => root.delete(recursive: true));
      final hostFile = File('${root.path}/host.sqlite');
      final hostSecureValues = <String, String>{};
      var host = await M03Fixture.open(
        file: hostFile,
        secureStorageValues: hostSecureValues,
      );
      const productId = 'r17-a05-sys002-sync-product';
      const customerId = 'r17-a05-sys002-unselected-customer';
      await host.store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'r17-a05-w1-sys002-sync-host-actor',
          fullName: 'R17 SYS-002 sync Host actor',
          username: 'r17-a05-w1-sys002-sync-host',
          passwordHash: '',
          roleId: 'r17-a05-w1-sys002-sync-host-role',
        ),
        currentRole: 'r17-a05-w1-sys002-sync-host-role',
        permissions: {
          AppPermission.backupExport,
          AppPermission.backupRestore,
          AppPermission.productsManage,
          AppPermission.customersManage,
        },
        rememberLogin: false,
      );
      await host.store.runtime.updateIdentityDuringSetup(
        host.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );
      final hostStoreId = host.store.runtime.identity.storeId;
      final hostBranchId = host.store.runtime.identity.branchId;
      final hostDeviceId = host.store.runtime.identity.deviceId;
      await host.store.catalog.addOrUpdateProduct(
        _syncProduct('Host archived sync product'),
      );
      await host.store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'Host archived unselected customer',
          phone: '555-0176',
          address: 'Controlled peer address',
        ),
      );
      final backup = await host.store.recovery.exportBackupJson();
      await host.store.catalog.addOrUpdateProduct(
        _syncProduct('Host current product before selected restore'),
      );
      await host.store.commerce.addOrUpdateCustomer(
        Customer(
          id: customerId,
          name: 'Host current unselected customer',
          phone: '555-0199',
          address: 'Must survive products-only restore',
        ),
      );
      await host.store.recovery.importBackupJson(
        backup,
        selectedSectionIds: const <String>{'products'},
      );
      expect(host.store.catalog.productById(productId)?.name,
          'Host archived sync product');
      expect(
        host.store.commerce.customers
            .singleWhere((customer) => customer.id == customerId)
            .name,
        'Host current unselected customer',
      );
      final hostEndpoint = DirectHostSyncEndpoint(host.store);
      final manifest = await hostEndpoint.handleRequest(
        'direct_client_snapshot_manifest',
        const <String, dynamic>{'deviceId': 'r17-sys002-controlled-client'},
      );
      final totalChunks = (manifest['totalChunks'] as num).toInt();
      final hostChunks = <Map<String, dynamic>>[];
      for (var index = 0; index < totalChunks; index++) {
        final response = await hostEndpoint.handleRequest(
          'direct_client_snapshot_chunk',
          <String, dynamic>{'deviceId': 'r17-sys002-controlled-client', 'index': index},
        );
        hostChunks.add(Map<String, dynamic>.from(response['chunk'] as Map));
      }
      final hostSnapshot = host.store.sync.snapshotPayloadFromChunks(hostChunks);
      final servedIdentity = Map<String, dynamic>.from(
        hostSnapshot['appIdentity'] as Map,
      );
      expect(servedIdentity['storeId'], hostStoreId);
      expect(servedIdentity['branchId'], hostBranchId);
      expect(
        ((hostSnapshot['products'] as List<dynamic>).single as Map)['name'],
        'Host archived sync product',
      );
      expect(
        ((hostSnapshot['customers'] as List<dynamic>).single as Map)['name'],
        'Host current unselected customer',
      );
      await host.close();

      final clientSecureValues = <String, String>{};
      final client = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        file: File('${root.path}/client.sqlite'),
        secureStorageValues: clientSecureValues,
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
      final clientHostDeviceId = client.store.runtime.identity.hostDeviceId;
      final controlledPeer = _ControlledInProcessPeerSession(
        manifest: Map<String, dynamic>.from(manifest),
        chunks: hostChunks,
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
      expect(client.store.runtime.identity.hostDeviceId, clientHostDeviceId);
      expect(
        controlledPeer.requests.map((request) => request['requestKind']),
        <String>[
          'direct_client_snapshot_manifest',
          ...List<String>.filled(totalChunks, 'direct_client_snapshot_chunk'),
          'direct_client_ack',
        ],
      );
      expect(
        controlledPeer.requests.map((request) => request['requestId']).toSet(),
        hasLength(totalChunks + 2),
      );
      expect(
        controlledPeer.requests.every((request) =>
            request['deviceId'] == client.store.sync.deviceId),
        isTrue,
      );
      expect(controlledPeer.acknowledgements, hasLength(1));
      final ack = controlledPeer.acknowledgements.single;
      expect(ack['deviceId'], client.store.sync.deviceId);
      expect(ack['ackSequence'], ack['appliedSequence']);
      expect(ack['ackSequence'], isA<int>());
      expect(ack['appliedCursor'], ack['ackCursor']);
      expect(client.store.catalog.productById(productId)?.name,
          'Host archived sync product');
      expect(
        client.store.commerce.customers
            .singleWhere((customer) => customer.id == customerId)
            .name,
        'Host current unselected customer',
      );
      final durableProducts = await BusinessSqliteStore.readProducts(
        client.database,
      );
      expect(
        durableProducts.singleWhere((product) => product.id == productId).name,
        'Host archived sync product',
      );
      final durableCustomers = await BusinessSqliteStore.readCustomers(
        client.database,
      );
      expect(
        durableCustomers.singleWhere((customer) => customer.id == customerId).name,
        'Host current unselected customer',
      );
    },
  );
}
