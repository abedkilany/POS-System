import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/services/direct_sync_protocol_service.dart';
import 'package:ventio/models/sync_change.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'Direct Host acknowledges an applied Client product command (R41)',
    () async {
      final host = await support.readyPhase5SqliteStore();
      final identity = host.runtime.identity;
      final endpoint = DirectHostSyncEndpoint(host);
      final createdAt = DateTime.utc(2026, 8, 6, 12);
      const changeId = 'audit-r41-direct-host-product-command';
      final command = SyncChange(
        id: changeId,
        entityType: 'product',
        entityId: 'audit-r41-direct-host-product',
        operation: 'create',
        deviceId: 'DV-AUDIT-R41-CLIENT',
        storeId: identity.storeId,
        branchId: identity.branchId,
        storeEpoch: identity.storeEpoch,
        createdAt: createdAt,
        payload: <String, dynamic>{
          'id': 'audit-r41-direct-host-product',
          'name': 'Direct Host accepted product',
          'code': 'AUD-R41-DIRECT-1',
          'price': 11,
          'cost': 4,
          'stock': 0,
          'createdAt': createdAt.toIso8601String(),
          'updatedAt': createdAt.toIso8601String(),
        },
      );

      final response = await endpoint.handleRequest(
        'direct_client_push',
        <String, dynamic>{
          'deviceId': 'DV-AUDIT-R41-CLIENT',
          'sequence': 0,
          'changes': <Map<String, dynamic>>[command.toJson()],
        },
      );

      expect(response['ackIds'], <String>[changeId]);
      expect(response['rejected'], isEmpty);
      expect(
        host.catalog.productById('audit-r41-direct-host-product')?.name,
        'Direct Host accepted product',
      );
      final authoritative = host.sync.changes.singleWhere(
        (change) => change.entityId == 'audit-r41-direct-host-product',
      );
      expect(authoritative.deviceId, identity.deviceId);
      expect(authoritative.sequence, greaterThan(0));
      expect(authoritative.isSynced, isTrue);
      final persisted = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT id, operation, sequence, is_synced
        FROM sync_events
        WHERE entity_type = 'product' AND entity_id = ?
        ''',
        variables: const <Variable<Object>>[
          Variable<String>('audit-r41-direct-host-product'),
        ],
      ).get();
      expect(persisted, hasLength(1));
      expect(persisted.single.read<String>('id'), authoritative.id);
      expect(persisted.single.read<String>('operation'), 'create');
      expect(persisted.single.read<int>('sequence'), authoritative.sequence);
      expect(persisted.single.read<int>('is_synced'), 1);
    },
  );

  test(
    'Direct Host rejects a client push claiming a foreign store (R44)',
    () async {
      final host = await support.readyPhase5SqliteStore();
      final identity = host.runtime.identity;
      final endpoint = DirectHostSyncEndpoint(host);
      final createdAt = DateTime.utc(2026, 8, 6, 13);
      const changeId = 'audit-r44-foreign-store-product-command';
      const productId = 'audit-r44-foreign-store-product';
      final command = SyncChange(
        id: changeId,
        entityType: 'product',
        entityId: productId,
        operation: 'create',
        deviceId: 'DV-UNPAIRED-CLAIM',
        storeId: 'ST-FOREIGN-CLAIM',
        branchId: 'BR-FOREIGN-CLAIM',
        storeEpoch: identity.storeEpoch,
        createdAt: createdAt,
        payload: <String, dynamic>{
          'id': productId,
          'name': 'Foreign claimed product',
          'code': 'AUD-R44-FOREIGN-1',
          'price': 11,
          'cost': 4,
          'stock': 0,
          'storeId': 'ST-FOREIGN-CLAIM',
          'branchId': 'BR-FOREIGN-CLAIM',
          'createdAt': createdAt.toIso8601String(),
          'updatedAt': createdAt.toIso8601String(),
        },
      );

      final response = await endpoint.handleRequest(
        'direct_client_push',
        <String, dynamic>{
          'deviceId': 'DV-UNPAIRED-CLAIM',
          'sequence': 987,
          'changes': <Map<String, dynamic>>[command.toJson()],
        },
      );

      expect(response['ackIds'], isEmpty);
      expect(
        (response['rejected'] as List<dynamic>)
            .any((item) => (item as Map)['id'] == changeId),
        isTrue,
      );
      expect(host.catalog.productById(productId), isNull);
    },
  );
}
