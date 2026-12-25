import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/warehouse_transfer_order.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-018-I-01 transfer order rejects untracked and missing products before writes',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const untrackedId = 'm02-w3-transfer-untracked';
      await store.catalog.addOrUpdateProduct(
        support
            .phase5Product(
              id: untrackedId,
              code: 'M02-W3-TRANSFER-UNTRACKED',
              stock: 0,
            )
            .copyWith(trackStock: false),
      );
      final source = await store.inventory.createWarehouse(
        name: 'M02 W3 invalid transfer source',
        code: 'M02-W3-ITS',
      );
      final destination = await store.inventory.createWarehouse(
        name: 'M02 W3 invalid transfer destination',
        code: 'M02-W3-ITD',
      );
      final db = SqliteMigrationManager.database!;
      final ordersBefore = await db.customSelect(
        'SELECT COUNT(*) AS n FROM warehouse_transfer_orders',
      ).getSingle();
      final movementsBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM stock_movements "
        "WHERE movement_type IN ('transfer_in', 'transfer_out')",
      ).getSingle();

      await expectLater(
        store.inventory.createWarehouseTransferOrder(
          fromWarehouseId: source.id,
          toWarehouseId: destination.id,
          items: const <WarehouseTransferOrderItem>[
            WarehouseTransferOrderItem(
              productId: untrackedId,
              productName: 'untrusted label',
              quantity: 1,
            ),
          ],
        ),
        throwsStateError,
      );
      await expectLater(
        store.inventory.createWarehouseTransferOrder(
          fromWarehouseId: source.id,
          toWarehouseId: destination.id,
          items: const <WarehouseTransferOrderItem>[
            WarehouseTransferOrderItem(
              productId: 'm02-w3-transfer-missing',
              productName: 'Missing product',
              quantity: 1,
            ),
          ],
        ),
        throwsArgumentError,
      );

      final orders = await db.customSelect(
        'SELECT COUNT(*) AS n FROM warehouse_transfer_orders',
      ).getSingle();
      expect(orders.read<int>('n'), ordersBefore.read<int>('n'));
      final movements = await db.customSelect(
        "SELECT COUNT(*) AS n FROM stock_movements "
        "WHERE movement_type IN ('transfer_in', 'transfer_out')",
      ).getSingle();
      expect(movements.read<int>('n'), movementsBefore.read<int>('n'));
    },
  );
}
