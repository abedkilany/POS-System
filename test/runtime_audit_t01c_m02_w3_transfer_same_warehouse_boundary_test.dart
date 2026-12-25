import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-018-I-01 same-warehouse transfer is rejected without durable effects',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm02-w3-same-warehouse-product',
          code: 'M02-W3-SAME-WH',
          stock: 0,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 same warehouse',
      );
      final db = SqliteMigrationManager.database!;
      final orderCount = await db.customSelect(
        'SELECT COUNT(*) AS count FROM warehouse_transfer_orders',
      ).getSingle();
      final movementCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM stock_movements "
        "WHERE type IN ('transfer_in', 'transfer_out')",
      ).getSingle();

      await expectLater(
        store.inventory.createWarehouseTransferOrder(
          fromWarehouseId: warehouse.id,
          toWarehouseId: warehouse.id,
          items: const <WarehouseTransferOrderItem>[
            WarehouseTransferOrderItem(
              productId: 'm02-w3-same-warehouse-product',
              productName: 'M02 W3 same warehouse product',
              quantity: 3,
            ),
          ],
        ),
        throwsArgumentError,
      );
      await expectLater(
        store.inventory.transferStock(
          productId: 'm02-w3-same-warehouse-product',
          fromWarehouseId: warehouse.id,
          toWarehouseId: warehouse.id,
          quantity: 3,
        ),
        throwsArgumentError,
      );

      final orderCountAfter = await db.customSelect(
        'SELECT COUNT(*) AS count FROM warehouse_transfer_orders',
      ).getSingle();
      final movementCountAfter = await db.customSelect(
        "SELECT COUNT(*) AS count FROM stock_movements "
        "WHERE type IN ('transfer_in', 'transfer_out')",
      ).getSingle();
      expect(orderCountAfter.read<int>('count'), orderCount.read<int>('count'));
      expect(
        movementCountAfter.read<int>('count'),
        movementCount.read<int>('count'),
      );
      expect(await store.inventory.recentTransferOrders(), isEmpty);
    },
  );
}
