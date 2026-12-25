import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/localized_domain_exception.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-009-I-01 batch adjustment rejects an untracked product before movement writes',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-untracked-batch-adjustment';
      const batchId = 'm02-w3-no-batch';
      await store.catalog.addOrUpdateProduct(
        support
            .phase5Product(
              id: productId,
              code: 'M02-W3-UNTRACKED-BATCH',
              stock: 0,
            )
            .copyWith(trackStock: false),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 untracked adjustment warehouse',
        code: 'M02-W3-UAW',
      );
      final db = SqliteMigrationManager.database!;

      await expectLater(
        store.inventory.adjustExpiryBatchStock(
          productId: productId,
          warehouseId: warehouse.id,
          batchId: batchId,
          quantityDelta: 1,
          reason: 'invalid untracked product adjustment',
        ),
        throwsA(isA<LocalizedDomainException>()),
      );

      final movements = await db.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements '
        'WHERE product_id = ? AND batch_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>(batchId),
        ],
      ).getSingle();
      expect(movements.read<int>('n'), 0);
      final batches = await db.customSelect(
        'SELECT COUNT(*) AS n FROM inventory_batches '
        'WHERE product_id = ? AND id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>(batchId),
        ],
      ).getSingle();
      expect(batches.read<int>('n'), 0);
    },
  );
}
