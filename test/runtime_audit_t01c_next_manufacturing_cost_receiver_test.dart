import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/direct_peer_protocol.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/secure_peer_session.dart';
import 'package:ventio/features/maintenance/product_cost_repair_service.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/manufacturing.dart';
import 'package:ventio/models/product.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

class _CapturedRepairPeer implements SecurePeerSession {
  _CapturedRepairPeer({
    this.snapshotManifest,
    this.snapshotChunks = const <Map<String, dynamic>>[],
    this.pullResponse,
    this.onAcknowledgement,
  });

  final Map<String, dynamic>? snapshotManifest;
  final List<Map<String, dynamic>> snapshotChunks;
  final Map<String, dynamic>? pullResponse;
  final Future<void> Function(Map<String, dynamic>)? onAcknowledgement;
  final StreamController<Map<String, dynamic>> _messages =
      StreamController<Map<String, dynamic>>.broadcast();
  final requests = <Map<String, dynamic>>[];
  final acknowledgements = <Map<String, dynamic>>[];

  @override
  String get transportType => 'controlled-direct-cost-repair';

  @override
  Stream<Map<String, dynamic>> get messages => _messages.stream;

  @override
  Future<void> send(String type, Map<String, dynamic> payload) async {
    if (type != 'direct_request') {
      throw StateError('Unexpected cost-repair peer frame: $type');
    }
    requests.add(Map<String, dynamic>.from(payload));
    final requestKind = payload['requestKind']?.toString() ?? '';
    late final Map<String, dynamic> response;
    switch (requestKind) {
      case 'direct_client_snapshot_manifest':
        final manifest = snapshotManifest;
        if (manifest == null) {
          throw StateError('No captured baseline snapshot manifest.');
        }
        response = manifest;
        break;
      case 'direct_client_snapshot_chunk':
        final index = (payload['index'] as num).toInt();
        response = <String, dynamic>{
          'index': index,
          'totalChunks': snapshotChunks.length,
          'chunk': snapshotChunks[index],
        };
        break;
      case 'direct_client_pull':
        final captured = pullResponse;
        if (captured == null) {
          throw StateError('No captured repair events.');
        }
        response = captured;
        break;
      case 'direct_client_ack':
        final acknowledgement = Map<String, dynamic>.from(payload);
        acknowledgements.add(acknowledgement);
        await onAcknowledgement?.call(acknowledgement);
        response = const <String, dynamic>{'accepted': true};
        break;
      default:
        throw StateError('Unexpected cost-repair peer request: $requestKind');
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

Future<({Map<String, dynamic> manifest, List<Map<String, dynamic>> chunks})>
    _captureSnapshot(M03Fixture host, String deviceId) async {
  final endpoint = DirectHostSyncEndpoint(host.store);
  final manifest = await endpoint.handleRequest(
    'direct_client_snapshot_manifest',
    <String, dynamic>{'deviceId': deviceId},
  );
  final totalChunks = (manifest['totalChunks'] as num).toInt();
  final chunks = <Map<String, dynamic>>[];
  for (var index = 0; index < totalChunks; index++) {
    final response = await endpoint.handleRequest(
      'direct_client_snapshot_chunk',
      <String, dynamic>{
        'deviceId': deviceId,
        'index': index,
        'jobId': manifest['jobId'],
      },
    );
    chunks.add(Map<String, dynamic>.from(response['chunk'] as Map));
  }
  return (manifest: manifest, chunks: chunks);
}

Future<List<Map<String, dynamic>>> _captureRepairChanges(
  M03Fixture host,
  int afterSequence,
) async {
  final rows = await host.database.customSelect(
    '''
    SELECT id, entity_type, entity_id, operation, device_id, store_id,
           branch_id, payload_json, is_synced, synced_at, store_epoch,
           sequence, created_at
    FROM sync_events
    WHERE sequence > ? AND entity_type IN ('product', 'inventory_batch_cost')
    ORDER BY sequence ASC
    ''',
    variables: <Variable<Object>>[Variable<int>(afterSequence)],
  ).get();
  return rows.map((row) {
    final data = row.data;
    return <String, dynamic>{
      'id': data['id'],
      'entityType': data['entity_type'],
      'entityId': data['entity_id'],
      'operation': data['operation'],
      'deviceId': data['device_id'],
      'storeId': data['store_id'],
      'branchId': data['branch_id'],
      'payload': jsonDecode(data['payload_json'] as String),
      'isSynced': (data['is_synced'] as num).toInt() != 0,
      'syncedAt': (data['synced_at'] as String).isEmpty
          ? null
          : data['synced_at'],
      'storeEpoch': data['store_epoch'],
      'sequence': data['sequence'],
      'createdAt': data['created_at'],
    };
  }).toList(growable: false);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUX-015.sync: atomic product and manufacturing batch cost repair reaches paired Client before ACK',
    () async {
      final root = await Directory.systemTemp.createTemp('r18-aux015-sync-');
      addTearDown(() => root.delete(recursive: true));
      final host = await M03Fixture.open(
        file: File('${root.path}/host.sqlite'),
        syncMode: SyncMode.directConnected,
        secureStorageValues: <String, String>{},
      );
      final db = host.database;
      const controlledClientId = 'r18-aux015-client';
      await host.store.runtime.updateIdentityDuringSetup(
        host.store.runtime.identity.copyWith(
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );
      await DirectSyncSettings(
        apiBaseUrl: 'https://direct.example.invalid',
        peerDeviceId: controlledClientId,
        setupComplete: true,
      ).save();
      const rawProductId = 'r18-aux015-sync-raw';
      const outputProductId = 'r18-aux015-sync-output';
      await host.store.catalog.addOrUpdateProduct(
        Product(
          id: rawProductId,
          code: 'R18-AUX015-RAW',
          name: 'Repair witness raw material',
          price: 9,
          cost: 2,
          stock: 0,
          category: 'AUX-015 sync',
        ),
      );
      await host.store.catalog.addOrUpdateProduct(
        Product(
          id: outputProductId,
          code: 'R18-AUX015-OUTPUT',
          name: 'Repair witness finished product',
          price: 18,
          cost: 0,
          stock: 0,
          category: 'AUX-015 sync',
        ),
      );
      final warehouse = await host.store.inventory.createWarehouse(
        name: 'AUX-015 repair warehouse',
        code: 'AUX015R',
      );
      await host.store.inventory.adjustStock(
        productId: rawProductId,
        warehouseId: warehouse.id,
        quantityDelta: 8,
        reason: 'AUX-015 repair witness opening raw stock',
      );
      final bom = await host.store.inventory.createBillOfMaterials(
        name: 'AUX-015 repair witness BOM',
        outputProductId: outputProductId,
        outputQuantity: 1,
        components: const <BillOfMaterialsLine>[
          BillOfMaterialsLine(
            productId: rawProductId,
            productName: 'Repair witness raw material',
            quantity: 2,
            unitCost: 2,
          ),
        ],
      );
      final order = await host.store.inventory.completeManufacturingOrder(
        bomId: bom.id,
        quantity: 1,
        rawMaterialsWarehouseId: warehouse.id,
        rawMaterialsWarehouseName: warehouse.name,
        finishedGoodsWarehouseId: warehouse.id,
        finishedGoodsWarehouseName: warehouse.name,
      );
      final batchRow = await db.customSelect(
        '''
        SELECT id, unit_cost, version FROM inventory_batches
        WHERE store_id = ? AND source_type = 'manufacturing_output'
          AND source_id = ? AND product_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>(host.store.runtime.identity.storeId),
          Variable<String>(order.id),
          const Variable<String>(outputProductId),
        ],
      ).getSingle();
      final batchId = batchRow.read<String>('id');
      final correctUnitCost = (batchRow.data['unit_cost'] as num).toDouble();
      expect(correctUnitCost, greaterThan(0));

      const failureTrigger = 'r18_aux015_abort_batch_cost_outbox';
      await db.customStatement(
        'UPDATE inventory_batches SET unit_cost = ? WHERE id = ?',
        <Object?>[99.0, batchId],
      );
      final baselineSequence = host.store.sync.latestStoredAuthoritativeSequence;
      final baseline = await _captureSnapshot(host, controlledClientId);
      await db.customStatement('''
        CREATE TRIGGER $failureTrigger
        BEFORE INSERT ON sync_events
        WHEN NEW.entity_type = 'inventory_batch_cost'
          AND NEW.entity_id = '$batchId'
        BEGIN
          SELECT RAISE(ABORT, 'AUX-015 batch cost outbox fault');
        END
      ''');
      final productBeforeRepair = await db.customSelect(
        'SELECT cost, version FROM products WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(outputProductId),
        ],
      ).getSingle();
      Object? injectedFailure;
      try {
        await ProductCostRepairService(host.store).repair();
      } catch (error) {
        injectedFailure = error;
      }
      expect(injectedFailure, isNotNull);
      expect(
        injectedFailure.toString(),
        contains('AUX-015 batch cost outbox fault'),
      );
      expect(
        (await db.customSelect(
          'SELECT unit_cost FROM inventory_batches WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(batchId)],
        ).getSingle()).read<double>('unit_cost'),
        99.0,
      );
      final productAfterFailure = await db.customSelect(
        'SELECT cost, version FROM products WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(outputProductId),
        ],
      ).getSingle();
      final failedEventCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM sync_events WHERE sequence > ? "
        "AND entity_type IN ('product', 'inventory_batch_cost')",
        variables: <Variable<Object>>[Variable<int>(baselineSequence)],
      ).getSingle();
      final failedQueueCount = await db.customSelect(
        '''
        SELECT COUNT(*) AS count FROM sync_queue q
        INNER JOIN sync_events e ON e.id = q.change_id
        WHERE e.sequence > ? AND e.entity_type = 'inventory_batch_cost'
          AND e.entity_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<int>(baselineSequence),
          Variable<String>(batchId),
        ],
      ).getSingle();
      expect(productAfterFailure.data, productBeforeRepair.data);
      expect(failedEventCount.read<int>('count'), 0);
      expect(failedQueueCount.read<int>('count'), 0);
      await db.customStatement('DROP TRIGGER $failureTrigger');

      final retry = await ProductCostRepairService(host.store).repair();
      expect(retry.repairedBatches, greaterThan(0));
      final repairedBatch = await db.customSelect(
        'SELECT unit_cost, version FROM inventory_batches WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(batchId)],
      ).getSingle();
      expect(
        (repairedBatch.data['unit_cost'] as num).toDouble(),
        closeTo(correctUnitCost, 0.000001),
      );
      final repairedProduct = await db.customSelect(
        'SELECT cost FROM products WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(outputProductId),
        ],
      ).getSingle();
      final repairEvents = await _captureRepairChanges(host, baselineSequence);
      expect(
        repairEvents.map((change) => change['entityType']),
        containsAll(<String>['product', 'inventory_batch_cost']),
      );
      expect(
        repairEvents.any((change) =>
            change['entityType'] == 'inventory_batch_cost' &&
            change['entityId'] == batchId &&
            (change['payload'] as Map<String, dynamic>)['unitCost'] ==
                (repairedBatch.data['unit_cost'] as num).toDouble()),
        isTrue,
      );
      final batchRepairQueueRows = await db.customSelect(
        '''
        SELECT q.target, q.status, e.sequence
        FROM sync_queue q
        INNER JOIN sync_events e ON e.id = q.change_id
        WHERE e.sequence > ? AND e.entity_type = 'inventory_batch_cost'
          AND e.entity_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<int>(baselineSequence),
          Variable<String>(batchId),
        ],
      ).get();
      expect(batchRepairQueueRows, hasLength(1));
      expect(batchRepairQueueRows.single.read<String>('target'), 'host');
      expect(batchRepairQueueRows.single.read<String>('status'), 'pending');

      final repairSequence = repairEvents
          .map((change) => (change['sequence'] as num).toInt())
          .reduce((left, right) => left > right ? left : right);
      final repairCursor = repairEvents.last['createdAt'] as String;
      final hostDeviceId = host.store.runtime.identity.deviceId;
      final hostStoreId = host.store.runtime.identity.storeId;
      final hostBranchId = host.store.runtime.identity.branchId;
      await host.close();

      final client = await M03Fixture.open(
        role: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        pairedHostDeviceId: hostDeviceId,
        file: File('${root.path}/client.sqlite'),
        secureStorageValues: <String, String>{},
      );
      await client.store.runtime.updateIdentityDuringSetup(
        client.store.runtime.identity.copyWith(
          deviceId: controlledClientId,
          storeId: hostStoreId,
          branchId: hostBranchId,
          hostDeviceId: hostDeviceId,
          syncMode: SyncMode.directConnected,
          activeSyncTransport: 'direct',
        ),
      );
      var durableBeforeBaselineAck = false;
      final baselinePeer = _CapturedRepairPeer(
        snapshotManifest: baseline.manifest,
        snapshotChunks: baseline.chunks,
        onAcknowledgement: (_) async {
          final clientBatch = await client.database.customSelect(
            'SELECT unit_cost FROM inventory_batches WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(batchId)],
          ).getSingle();
          expect((clientBatch.data['unit_cost'] as num).toDouble(), 99.0);
          durableBeforeBaselineAck = true;
        },
      );
      final baselineSession = DirectPeerRequestSession(baselinePeer);
      addTearDown(() async {
        await baselineSession.close();
        await baselinePeer.close();
      });
      final baselineResult = await DirectClientSyncService(
        client.store,
        baselineSession,
      ).rebuildFromHostSnapshot();
      expect(baselineResult.ok, isTrue);
      expect(durableBeforeBaselineAck, isTrue);
      final baselineBatch = await client.database.customSelect(
        'SELECT unit_cost FROM inventory_batches WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(batchId)],
      ).getSingle();
      expect(
        (baselineBatch.data['unit_cost'] as num).toDouble(),
        99.0,
      );

      var durableBeforeRepairAck = false;
      final repairPeer = _CapturedRepairPeer(
        pullResponse: <String, dynamic>{
          'ok': true,
          'needsSnapshot': false,
          'changes': repairEvents,
          'generatedSequence': repairSequence,
          'latestSequence': repairSequence,
          'generatedAt': repairCursor,
          'hasMoreChanges': false,
        },
        onAcknowledgement: (ack) async {
          final clientBatch = await client.database.customSelect(
            'SELECT unit_cost, version FROM inventory_batches WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(batchId)],
          ).getSingle();
          final clientProduct = await client.database.customSelect(
            'SELECT cost FROM products WHERE id = ?',
            variables: const <Variable<Object>>[
              Variable<String>(outputProductId),
            ],
          ).getSingle();
          expect(
            (clientBatch.data['unit_cost'] as num).toDouble(),
            closeTo(
              (repairedBatch.data['unit_cost'] as num).toDouble(),
              0.000001,
            ),
          );
          expect(
            clientBatch.read<int>('version'),
            repairedBatch.read<int>('version'),
          );
          expect(
            clientProduct.read<double>('cost'),
            repairedProduct.read<double>('cost'),
          );
          expect(ack['ackSequence'], repairSequence);
          durableBeforeRepairAck = true;
        },
      );
      final repairSession = DirectPeerRequestSession(repairPeer);
      addTearDown(() async {
        await repairSession.close();
        await repairPeer.close();
      });
      final synced = await DirectClientSyncService(
        client.store,
        repairSession,
      ).pullChanges();
      expect(synced.ok, isTrue);
      expect(durableBeforeRepairAck, isTrue);
      expect(repairPeer.acknowledgements, hasLength(1));
      expect(
        repairPeer.requests.singleWhere(
          (request) => request['requestKind'] == 'direct_client_pull',
        )['sinceSequence'],
        baselineSequence,
      );
    },
  );
}
