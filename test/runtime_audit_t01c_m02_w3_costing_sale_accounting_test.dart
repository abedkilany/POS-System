import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/product_costing.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-003-X-01 costing method setting reaches sale COGS and inventory journal',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-costing-sale-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W3-COSTING-SALE',
          name: 'M02 W3 Costing Sale Product',
          stock: 0,
          cost: 2,
          price: 10,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 costing sale warehouse',
        code: 'M02-W3-CSW',
      );
      await store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.fifo,
        reason: 'M02 W3 sales accounting receiver',
      );

      final firstPurchase = await store.commerce.createPurchase(
        supplierId: 'm02-w3-costing-supplier',
        supplierName: 'M02 W3 Costing Supplier',
        warehouseId: warehouse.id,
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M02 W3 Costing Sale Product',
            quantity: 2,
            unitCost: 2,
          ),
        ],
      );
      await store.commerce.createPurchase(
        supplierId: 'm02-w3-costing-supplier',
        supplierName: 'M02 W3 Costing Supplier',
        warehouseId: warehouse.id,
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M02 W3 Costing Sale Product',
            quantity: 2,
            unitCost: 6,
          ),
        ],
      );
      final firstLayer = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, unit_cost FROM inventory_batches '
        'WHERE product_id = ? AND source_type = ? AND source_id = ? '
        'AND deleted_at = ?',
        variables: <Variable<Object>>[
          const Variable<String>(productId),
          const Variable<String>('purchase'),
          Variable<String>(firstPurchase.id),
          const Variable<String>(''),
        ],
      ).getSingle();
      expect(firstLayer.read<double>('unit_cost'), 2);

      final sale = await store.commerce.createSale(
        customerName: 'M02 W3 Costing Sale Customer',
        paymentMethod: 'Cash',
        paymentStatus: 'paid',
        warehouseId: warehouse.id,
        warehouseName: warehouse.name,
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M02 W3 Costing Sale Product',
            quantity: 1,
            unitPrice: 10,
          ),
        ],
      );

      final db = SqliteMigrationManager.database!;
      final saleItem = await db.customSelect(
        'SELECT id, unit_cost, costing_method_at_sale FROM sale_items '
        'WHERE sale_id = ? AND product_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          const Variable<String>(productId),
        ],
      ).getSingle();
      expect(saleItem.read<String>('costing_method_at_sale'), 'fifo');
      expect(saleItem.read<double>('unit_cost'), 2);

      final consumedLayer = await db.customSelect(
        'SELECT layer_id, quantity, unit_cost '
        'FROM sale_item_cost_layer_consumptions WHERE sale_item_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(saleItem.read<String>('id')),
        ],
      ).getSingle();
      expect(consumedLayer.read<String>('layer_id'), firstLayer.read<String>('id'));
      expect(consumedLayer.read<double>('quantity'), 1);
      expect(consumedLayer.read<double>('unit_cost'), 2);

      final cogsAccount = await AccountingService.resolveAccountRoleForDatabase(
        db,
        'cogs',
      );
      final inventoryAccount =
          await AccountingService.resolveAccountRoleForDatabase(
        db,
        'inventory_asset',
      );
      final journal = await db.customSelect(
        'SELECT jl.account_id, jl.debit, jl.credit '
        'FROM journal_lines jl INNER JOIN journal_entries je '
        'ON je.id = jl.entry_id '
        "WHERE je.reference_type = 'sale' AND je.reference_id = ? "
        "AND je.status = 'posted' AND je.deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).get();
      final cogsLine = journal.singleWhere(
        (row) => row.read<String>('account_id') == cogsAccount,
      );
      final inventoryLine = journal.singleWhere(
        (row) => row.read<String>('account_id') == inventoryAccount,
      );
      expect(cogsLine.read<double>('debit'), 2);
      expect(cogsLine.read<double>('credit'), 0);
      expect(inventoryLine.read<double>('debit'), 0);
      expect(inventoryLine.read<double>('credit'), 2);

      final costingSetting = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('inventory_costing_method_v1'),
        ],
      ).getSingle();
      expect(costingSetting.read<String>('value'), 'fifo');
    },
  );
}
