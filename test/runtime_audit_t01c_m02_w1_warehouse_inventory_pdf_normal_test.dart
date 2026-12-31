import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/warehouse_inventory_pdf_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-025-N-01 warehouse inventory output builds for persisted stock',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'm02-w1-inv025-pdf-product',
        code: 'M02-W1-INV025',
        name: 'INV-025 warehouse report item',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(product);
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W1 inventory report warehouse',
        code: 'M02-W1-INV025',
      );
      await store.inventory.adjustStock(
        productId: product.id,
        warehouseId: warehouse.id,
        quantityDelta: 3,
        reason: 'warehouse report fixture',
      );
      final database = SqliteMigrationManager.database!;
      final stockBefore = await database.customSelect(
        '''SELECT COALESCE(SUM(quantity), 0) AS quantity
           FROM inventory_batch_balances
           WHERE product_id = ? AND warehouse_id = ?''',
        variables: <Variable<Object>>[
          Variable<String>(product.id),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();
      expect(stockBefore.read<double>('quantity'), 3);
      final movementCountBefore = await database.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements WHERE product_id = ?',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();

      final report = await WarehouseInventoryPdfService.buildWarehouseInventoryPdf(
        warehouse: warehouse,
        rows: <WarehouseInventoryPdfRow>[
          WarehouseInventoryPdfRow(product: product, stock: 3),
        ],
        profile: store.runtime.profile,
      );

      expect(report.length, greaterThan(100));
      expect(String.fromCharCodes(report.take(5)), '%PDF-');
      final stockAfter = await database.customSelect(
        '''SELECT COALESCE(SUM(quantity), 0) AS quantity
           FROM inventory_batch_balances
           WHERE product_id = ? AND warehouse_id = ?''',
        variables: <Variable<Object>>[
          Variable<String>(product.id),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();
      final movementCountAfter = await database.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements WHERE product_id = ?',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      expect(stockAfter.read<double>('quantity'), 3);
      expect(
        movementCountAfter.read<int>('n'),
        movementCountBefore.read<int>('n'),
      );
    },
  );
}
