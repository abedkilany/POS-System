import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/sqlite_sync_state_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/sync_change.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'AppStore remote transfer replay persists the received transfer row',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final identity = store.runtime.identity;
      final timestamp = DateTime.utc(2026, 8, 3, 13);

      await store.sync.applyRemoteChanges(<SyncChange>[
        SyncChange(
          id: 'audit-r45-app-store-transfer-event',
          entityType: 'warehouse_transfer_order',
          entityId: 'audit-r45-app-store-transfer',
          operation: 'upsert',
          deviceId: 'AUDIT-R45-REMOTE',
          storeId: identity.storeId,
          branchId: identity.branchId,
          storeEpoch: identity.storeEpoch,
          sequence: 1,
          createdAt: timestamp,
          payload: <String, dynamic>{
            'id': 'audit-r45-app-store-transfer',
            'orderNo': 'R45-TRANSFER-APP-1',
            'fromWarehouseId': 'audit-r45-app-source',
            'fromWarehouseName': 'Source',
            'toWarehouseId': 'audit-r45-app-destination',
            'toWarehouseName': 'Destination',
            'date': timestamp.toIso8601String(),
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'productId': 'audit-r45-app-product',
                'productName': 'R45 AppStore product',
                'quantity': 1,
                'baseQuantity': 1,
                'batchId': 'audit-r45-app-batch',
              },
            ],
            'status': 'completed',
            'createdAt': timestamp.toIso8601String(),
            'updatedAt': timestamp.toIso8601String(),
            'storeId': identity.storeId,
            'branchId': identity.branchId,
            'version': 1,
          },
        ),
        SyncChange(
          id: 'audit-r45-app-store-batch-event',
          entityType: 'inventory_batch',
          entityId: 'audit-r45-app-store-batch',
          operation: 'upsert',
          deviceId: 'AUDIT-R45-REMOTE',
          storeId: identity.storeId,
          branchId: identity.branchId,
          storeEpoch: identity.storeEpoch,
          sequence: 2,
          createdAt: timestamp,
          payload: <String, dynamic>{
            'id': 'audit-r45-app-store-batch',
            'productId': 'audit-r45-app-product',
            'productName': 'R45 AppStore product',
            'sourceType': 'purchase',
            'sourceId': 'audit-r45-app-purchase',
            'sourceLineId': 'audit-r45-app-line',
            'unitCost': 5,
            'initialQuantity': 3,
            'storeId': identity.storeId,
            'branchId': identity.branchId,
            'createdAt': timestamp.toIso8601String(),
          },
        ),
        SyncChange(
          id: 'audit-r45-app-store-accounting-event',
          entityType: 'cash_accounting_delta',
          entityId: 'audit-r45-app-setting',
          operation: 'upsert',
          deviceId: 'AUDIT-R45-REMOTE',
          storeId: identity.storeId,
          branchId: identity.branchId,
          storeEpoch: identity.storeEpoch,
          sequence: 3,
          createdAt: timestamp,
          payload: <String, dynamic>{
            'collections': <String, dynamic>{
              'accountingSettings': <Map<String, dynamic>>[
                <String, dynamic>{
                  'key': 'audit-r45-app-setting',
                  'value': 'app-store-remote',
                  'updated_at': timestamp.toIso8601String(),
                },
              ],
            },
          },
        ),
      ]);

      final db = SqliteMigrationManager.database!;
      final transferRow = await db.customSelect(
        'SELECT payload_json FROM warehouse_transfer_orders WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('audit-r45-app-store-transfer'),
        ],
      ).getSingleOrNull();
      final batchRow = await db.customSelect(
        'SELECT source_id FROM inventory_batches WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('audit-r45-app-store-batch'),
        ],
      ).getSingleOrNull();
      final accountingRow = await db.customSelect(
        'SELECT value FROM accounting_settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('audit-r45-app-setting'),
        ],
      ).getSingleOrNull();

      expect(transferRow, isNotNull);
      expect(
        transferRow!.read<String>('payload_json'),
        contains('audit-r45-app-batch'),
      );
      expect(batchRow, isNotNull);
      expect(batchRow!.read<String>('source_id'), 'audit-r45-app-purchase');
      expect(accountingRow, isNotNull);
      expect(accountingRow!.read<String>('value'), 'app-store-remote');
    },
  );

  test(
    'authoritative replay stores batch, transfer, and accounting delta rows',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final identity = store.runtime.identity;
      final timestamp = DateTime.utc(2026, 8, 3, 12).toIso8601String();
      final changes = <SyncChange>[
        SyncChange(
          id: 'audit-r45-batch-event',
          entityType: 'inventory_batch',
          entityId: 'audit-r45-batch',
          operation: 'upsert',
          deviceId: 'AUDIT-R45-REMOTE',
          storeId: identity.storeId,
          branchId: identity.branchId,
          storeEpoch: identity.storeEpoch,
          sequence: 1,
          createdAt: DateTime.parse(timestamp),
          payload: <String, dynamic>{
            'id': 'audit-r45-batch',
            'productId': 'audit-r45-product',
            'productName': 'R45 batch product',
            'supplierBatchNumber': 'R45-LOT',
            'status': 'active',
            'sourceType': 'purchase',
            'sourceId': 'audit-r45-purchase',
            'sourceLineId': 'audit-r45-purchase-line',
            'unitCost': 7,
            'initialQuantity': 4,
            'costCurrency': 'USD',
            'exchangeRate': 1,
            'receivedAt': timestamp,
            'createdAt': timestamp,
            'updatedAt': timestamp,
            'storeId': identity.storeId,
            'branchId': identity.branchId,
            'version': 1,
          },
        ),
        SyncChange(
          id: 'audit-r45-transfer-event',
          entityType: 'warehouse_transfer_order',
          entityId: 'audit-r45-transfer',
          operation: 'upsert',
          deviceId: 'AUDIT-R45-REMOTE',
          storeId: identity.storeId,
          branchId: identity.branchId,
          storeEpoch: identity.storeEpoch,
          sequence: 2,
          createdAt: DateTime.parse(timestamp),
          payload: <String, dynamic>{
            'id': 'audit-r45-transfer',
            'orderNo': 'R45-TRANSFER-1',
            'fromWarehouseId': 'audit-r45-source',
            'fromWarehouseName': 'Source',
            'toWarehouseId': 'audit-r45-destination',
            'toWarehouseName': 'Destination',
            'date': timestamp,
            'items': <Map<String, dynamic>>[
              <String, dynamic>{
                'productId': 'audit-r45-product',
                'productName': 'R45 batch product',
                'quantity': 2,
                'baseQuantity': 2,
                'batchId': 'audit-r45-batch',
              },
            ],
            'status': 'completed',
            'createdAt': timestamp,
            'updatedAt': timestamp,
            'storeId': identity.storeId,
            'branchId': identity.branchId,
            'version': 1,
          },
        ),
        SyncChange(
          id: 'audit-r45-accounting-event',
          entityType: 'cash_accounting_delta',
          entityId: 'audit-r45-setting',
          operation: 'upsert',
          deviceId: 'AUDIT-R45-REMOTE',
          storeId: identity.storeId,
          branchId: identity.branchId,
          storeEpoch: identity.storeEpoch,
          sequence: 3,
          createdAt: DateTime.parse(timestamp),
          payload: <String, dynamic>{
            'collections': <String, dynamic>{
              'accountingSettings': <Map<String, dynamic>>[
                <String, dynamic>{
                  'key': 'audit-r45-setting',
                  'value': 'remote-value',
                  'updated_at': timestamp,
                },
              ],
            },
          },
        ),
      ];

      await const SqliteSyncStateService()
          .applyAuthoritativeSyncChangesToSqliteTransaction(store, changes);

      final db = SqliteMigrationManager.database!;
      final batch = await db.customSelect(
        'SELECT product_id, source_id, source_line_id FROM inventory_batches WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('audit-r45-batch'),
        ],
      ).getSingle();
      final transfer = await db.customSelect(
        'SELECT payload_json FROM warehouse_transfer_orders WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('audit-r45-transfer'),
        ],
      ).getSingle();
      final setting = await db.customSelect(
        'SELECT value FROM accounting_settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('audit-r45-setting'),
        ],
      ).getSingle();
      final storedEvents = await db.customSelect(
        '''SELECT entity_type, entity_id FROM sync_changes
           WHERE id IN (?, ?, ?) ORDER BY sequence''',
        variables: const <Variable<Object>>[
          Variable<String>('audit-r45-batch-event'),
          Variable<String>('audit-r45-transfer-event'),
          Variable<String>('audit-r45-accounting-event'),
        ],
      ).get();

      expect(batch.read<String>('product_id'), 'audit-r45-product');
      expect(batch.read<String>('source_id'), 'audit-r45-purchase');
      expect(batch.read<String>('source_line_id'), 'audit-r45-purchase-line');
      expect(transfer.read<String>('payload_json'), contains('audit-r45-batch'));
      expect(setting.read<String>('value'), 'remote-value');
      expect(storedEvents.map((row) => row.read<String>('entity_type')), [
        'inventory_batch',
        'warehouse_transfer_order',
        'cash_accounting_delta',
      ]);
      expect(storedEvents.map((row) => row.read<String>('entity_id')), [
        'audit-r45-batch',
        'audit-r45-transfer',
        'audit-r45-setting',
      ]);
    },
  );
}
