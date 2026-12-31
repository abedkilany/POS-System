// T02 targeted integration: 874126bdde840a089a938be87abf42a802ce61e3
// Original witness: test/runtime_audit_stock_settings_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/product_costing.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _seed(bool allow) async {
  final store = await support.readyPhase5SqliteStore();
  await store.runtime.updateStoreProfile(
    store.runtime.profile.copyWith(allowNegativeStock: allow));
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-policy', code: 'AUD-POL', stock: 0, price: 10, cost: 4));
  await _receive(store, 2);
  return store;
}

Future<void> _receive(AppStore store, double quantity) async {
  await store.commerce.createPurchase(supplierId: 'audit-s', supplierName: 'Supplier',
    receiveNow: true, paymentMethod: 'Credit', paymentStatus: 'credit',
    items: [PurchaseItem(productId: 'audit-policy', productName: 'Coffee',
      quantity: quantity, unitCost: 4)]);
}

Future<void> _sell(AppStore store) async {
  await store.commerce.createSale(customerId: 'audit-c', customerName: 'Customer',
    paymentMethod: 'Credit', paymentStatus: 'credit', items: const [
      SaleItem(productId: 'audit-policy', productName: 'Coffee', quantity: 3, unitPrice: 10)
    ]);
}

Future<double> _openDeficit() async {
  final row = await SqliteMigrationManager.database!.customSelect("""
    SELECT COALESCE(SUM(quantity_open), 0) AS n FROM inventory_stock_deficits
    WHERE product_id = ? AND status = 'open'
  """, variables: <Variable<Object>>[const Variable<String>('audit-policy')]).getSingle();
  return (row.data['n'] as num).toDouble();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);





  test(
    'AUD-T01C-M02-W2-INV-003-CALC-01 selected weighted average drives sale cost',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'w2-inv-003-costing',
          code: 'W2-INV-003',
          stock: 0,
          price: 10,
          cost: 2,
        ),
      );
      await store.commerce.createPurchase(
        supplierId: 'w2-inv-003-supplier',
        supplierName: 'W2 costing supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'w2-inv-003-costing',
            productName: 'W2 costing product',
            quantity: 2,
            unitCost: 3,
          ),
        ],
      );
      await store.commerce.createPurchase(
        supplierId: 'w2-inv-003-supplier',
        supplierName: 'W2 costing supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'w2-inv-003-costing',
            productName: 'W2 costing product',
            quantity: 4,
            unitCost: 7,
          ),
        ],
      );
      await store.catalog.ensureProductCostsLoaded();
      const fixtureExpectedAverage = (2 * 3 + 4 * 7) / 6;
      final weightedAverage = store.catalog.productCosts
          .singleWhere((cost) => cost.productId == 'w2-inv-003-costing')
          .averageCost;
      expect(weightedAverage, closeTo(fixtureExpectedAverage, 0.000001));

      await store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.weightedAverage,
        reason: 'W2 indexed calculation witness',
      );
      final sale = await store.commerce.createSale(
        customerId: 'w2-inv-003-customer',
        customerName: 'W2 costing customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: 'w2-inv-003-costing',
            productName: 'W2 costing product',
            quantity: 3,
            unitPrice: 10,
          ),
        ],
      );

      expect(store.inventory.inventoryCostingMethod,
          InventoryCostingMethod.weightedAverage);
      expect(sale.items.single.costingMethodAtSale,
          InventoryCostingMethod.weightedAverage);
      expect(
        sale.items.single.lineCost,
        closeTo(fixtureExpectedAverage * 3, 0.000001),
      );
      final durableSaleItem = await SqliteMigrationManager.database!
          .customSelect(
        '''
        SELECT quantity, unit_cost, costing_method_at_sale
        FROM sale_items WHERE sale_id = ? AND product_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>(sale.id),
          Variable<String>('w2-inv-003-costing'),
        ],
      ).getSingleOrNull();
      expect(durableSaleItem, isNotNull);
      expect(
        durableSaleItem!.read<double>('quantity'),
        3,
      );
      expect(
        durableSaleItem.read<String>('costing_method_at_sale'),
        InventoryCostingMethod.weightedAverage.code,
      );
      expect(
        durableSaleItem.read<double>('unit_cost'),
        closeTo(fixtureExpectedAverage, 0.000001),
      );
      expect(
        durableSaleItem.read<double>('unit_cost') *
            durableSaleItem.read<double>('quantity'),
        closeTo(fixtureExpectedAverage * 3, 0.000001),
      );
    },
  );

}
