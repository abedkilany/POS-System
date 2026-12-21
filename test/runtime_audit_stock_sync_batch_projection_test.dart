import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/sqlite_sync_state_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/stock_movement.dart';
import 'package:ventio/models/sync_change.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test(
    'synced stock movement updates its warehouse and batch valuation',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      const productId = 'audit-r46-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'AUD-R46',
          stock: 0,
          cost: 4,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'audit-r46-supplier',
        supplierName: 'R46 supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'R46 batch product',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      final identity = store.runtime.identity;
      final db = SqliteMigrationManager.database!;
      final balanceBefore = await db.customSelect(
        '''
        SELECT bb.id, bb.batch_id, bb.warehouse_id, bb.quantity
        FROM inventory_batch_balances bb
        WHERE bb.store_id = ? AND bb.product_id = ? AND bb.quantity > 0
        LIMIT 1
        ''',
        variables: <Variable<Object>>[
          Variable<String>(identity.storeId),
          const Variable<String>(productId),
        ],
      ).getSingle();
      expect(balanceBefore.read<double>('quantity'), 5);
      final batchId = balanceBefore.read<String>('batch_id');
      final warehouseId = balanceBefore.read<String>('warehouse_id');
      final movement = StockMovement(
        id: 'audit-r46-remote-sale-movement',
        productId: productId,
        productName: 'R46 batch product',
        type: 'sale',
        quantity: -2,
        date: DateTime.utc(2026, 8, 2, 12),
        warehouseId: warehouseId,
        batchId: batchId,
        unitCost: 4,
        movementGroupId: 'audit-r46-group',
        idempotencyKey: 'audit-r46-remote-sale-key',
        deviceId: 'AUDIT-R46-REMOTE',
        storeId: identity.storeId,
        branchId: identity.branchId,
      );

      await const SqliteSyncStateService()
          .applyAuthoritativeSyncChangesToSqliteTransaction(
        store,
        <SyncChange>[
          SyncChange(
            id: movement.id,
            entityType: 'stock_movement',
            entityId: movement.id,
            operation: 'sale',
            deviceId: movement.deviceId,
            storeId: identity.storeId,
            branchId: identity.branchId,
            storeEpoch: identity.storeEpoch,
            sequence: 1,
            createdAt: movement.date,
            payload: movement.toJson(),
          ),
        ],
      );

      final warehouse = await db.customSelect(
        '''
        SELECT SUM(quantity) AS quantity FROM warehouse_inventory
        WHERE store_id = ? AND warehouse_id = ? AND product_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>(identity.storeId),
          Variable<String>(warehouseId),
          const Variable<String>(productId),
        ],
      ).getSingle();
      final batch = await db.customSelect(
        '''
        SELECT SUM(quantity) AS quantity FROM inventory_batch_balances
        WHERE store_id = ? AND warehouse_id = ? AND product_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>(identity.storeId),
          Variable<String>(warehouseId),
          const Variable<String>(productId),
        ],
      ).getSingle();
      final movementCount = await db.customSelect(
        'SELECT COUNT(*) AS count FROM stock_movements WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('audit-r46-remote-sale-movement'),
        ],
      ).getSingle();
      final valuation = await AccountingService.inventoryValuationReport();

      expect(warehouse.read<double>('quantity'), 3);
      expect(batch.read<double>('quantity'), 3);
      expect(movementCount.read<int>('count'), 1);
      expect(
        valuation.singleWhere((row) => row.productId == productId).totalValue,
        12,
      );
    },
  );
}
