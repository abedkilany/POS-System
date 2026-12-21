import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/stock_transaction_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/stock_movement.dart';
import 'package:ventio/models/warehouse.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'stock movement event uses the current post-reset store epoch',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-r40-product',
          code: 'AUD-R40',
          stock: 0,
        ),
      );
      await store.runtime.updateIdentityDuringSetup(
        store.runtime.identity.copyWith(storeEpoch: 2),
      );
      final identity = store.runtime.identity;
      final service = StockTransactionService(
        SqliteMigrationManager.database!,
        deviceId: identity.deviceId,
        defaultStoreId: identity.storeId,
        defaultBranchId: identity.branchId,
        defaultSyncTarget: 'local',
      );
      const movementId = 'audit-r40-epoch-two-movement';
      await service.recordMovementsAtomically(
        operationType: 'audit_adjustment',
        documentType: 'inventory_adjustment',
        documentId: 'audit-r40-epoch-two',
        movementGroupId: 'audit-r40-epoch-two-group',
        idempotencyKey: 'audit-r40-epoch-two-key',
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: identity.deviceId,
        syncTarget: 'local',
        movements: <StockMovement>[
          StockMovement(
            id: movementId,
            productId: 'audit-r40-product',
            productName: 'R40 epoch fixture',
            type: 'adjustment_in',
            quantity: 1,
            date: DateTime.utc(2026, 8, 3),
            warehouseId: Warehouse.defaultId,
            movementGroupId: 'audit-r40-epoch-two-group',
            idempotencyKey: 'audit-r40-epoch-two-movement-key',
          ),
        ],
      );

      final event = await SqliteMigrationManager.database!.customSelect(
        'SELECT store_epoch FROM sync_events WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(movementId),
        ],
      ).getSingle();
      expect(event.read<int>('store_epoch'), 2);
    },
  );
}
