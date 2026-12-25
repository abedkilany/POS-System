import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-009-N-01 expiry batch quantity adjustment persists movement',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-expiry-adjust-product';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-EXPIRY-ADJUST',
        stock: 0,
        cost: 2,
      ));
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 expiry adjustment warehouse',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 3,
        reason: 'Create a real batch for quantity adjustment',
        adjustmentCategory: 'opening',
        operationReferenceId: 'm02-w3-expiry-adjust-seed',
      );
      final db = SqliteMigrationManager.database!;
      final batch = await db.customSelect(
        'SELECT id FROM inventory_batches WHERE product_id = ? '
        'AND store_id = ? AND status = ?',
        variables: <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>(store.runtime.identity.storeId),
          Variable<String>('active'),
        ],
      ).getSingle();
      final batchId = batch.read<String>('id');
      final before = await db.customSelect(
        'SELECT quantity, version FROM inventory_batch_balances '
        'WHERE batch_id = ? AND warehouse_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(batchId),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();
      expect(before.read<double>('quantity'), 3);

      await store.inventory.adjustExpiryBatchStock(
        productId: productId,
        warehouseId: warehouse.id,
        batchId: batchId,
        quantityDelta: 1,
        reason: 'Add one unit to the dated batch',
        adjustmentCategory: 'other',
      );

      final after = await db.customSelect(
        'SELECT quantity, version FROM inventory_batch_balances '
        'WHERE batch_id = ? AND warehouse_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(batchId),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();
      expect(after.read<double>('quantity'), 4);
      expect(after.read<int>('version'), before.read<int>('version') + 1);
      final movement = await db.customSelect(
        'SELECT product_id, batch_id, warehouse_id, quantity, reason '
        'FROM stock_movements WHERE batch_id = ? AND warehouse_id = ? '
        'AND reason = ? AND deleted_at = ? ORDER BY created_at DESC LIMIT 1',
        variables: <Variable<Object>>[
          Variable<String>(batchId),
          Variable<String>(warehouse.id),
          Variable<String>('Add one unit to the dated batch'),
          const Variable<String>(''),
        ],
      ).getSingle();
      expect(movement.read<String>('product_id'), productId);
      expect(movement.read<String>('batch_id'), batchId);
      expect(movement.read<String>('warehouse_id'), warehouse.id);
      expect(movement.read<double>('quantity'), 1);
      expect(movement.read<String>('reason'), 'Add one unit to the dated batch');
    },
  );
}
