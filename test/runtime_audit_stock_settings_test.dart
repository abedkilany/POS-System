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

  test('negative stock disabled rejects sale and preserves available stock', () async {
    final store = await _seed(false);
    await expectLater(_sell(store), throwsA(anything));
    expect(await store.inventory.totalStockFromSqlite('audit-policy'), 2);
    expect(await _openDeficit(), 0);
    expect(store.commerce.sales.where((s) => !s.isCancelled && !s.isDeleted), isEmpty);
  });

  test('negative stock enabled records deficit and later receipt settles it', () async {
    final store = await _seed(true);
    await _sell(store);
    expect(await _openDeficit(), 1);
    await _receive(store, 3);
    expect(await _openDeficit(), 0);
    expect(await store.inventory.totalStockFromSqlite('audit-policy'), 2);
  });

  test('default costing uses Unified Batch and repeated selection is stable', () async {
    final store = await support.readyPhase5SqliteStore();
    expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.batch);
    await store.inventory.setInventoryCostingMethod(InventoryCostingMethod.batch,
      reason: 'audit');
    final history = store.catalog.costingMethodHistory.length;
    final durableHistoryBefore = await SqliteMigrationManager.database!
        .customSelect(
      'SELECT COUNT(*) AS n FROM costing_method_history',
    ).getSingle();
    await store.inventory.setInventoryCostingMethod(InventoryCostingMethod.batch,
      reason: 'retry');
    expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.batch);
    expect(store.catalog.costingMethodHistory.length, history);
    final durableHistoryAfter = await SqliteMigrationManager.database!
        .customSelect(
      'SELECT COUNT(*) AS n FROM costing_method_history',
    ).getSingle();
    expect(
      durableHistoryAfter.read<int>('n'),
      durableHistoryBefore.read<int>('n'),
    );
  });

  test(
    'costing-method transitions persist one active history row and close the prior row',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.batch,
        reason: 'audit establish initial method',
      );
      final initialCount = store.catalog.costingMethodHistory.length;
      expect(initialCount, greaterThan(0));
      await store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.fifo,
        reason: 'audit transition to FIFO',
      );
      expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.fifo);
      expect(store.catalog.costingMethodHistory, hasLength(initialCount + 1));
      final fifoRow = store.catalog.costingMethodHistory.singleWhere(
        (entry) =>
            entry.method == InventoryCostingMethod.fifo &&
            entry.effectiveTo == null,
      );
      expect(fifoRow.reason, 'audit transition to FIFO');
      expect(
        store.catalog.costingMethodHistory
            .where((entry) => entry.effectiveTo == null),
        hasLength(1),
      );

      await store.inventory.setInventoryCostingMethod(
        InventoryCostingMethod.batch,
        reason: 'audit transition to Unified Batch',
      );
      expect(store.inventory.inventoryCostingMethod, InventoryCostingMethod.batch);
      expect(store.catalog.costingMethodHistory, hasLength(initialCount + 2));
      final history = store.catalog.costingMethodHistory;
      expect(
        history.where((entry) => entry.method == InventoryCostingMethod.fifo),
        hasLength(1),
      );
      expect(
        history.singleWhere((entry) => entry.id == fifoRow.id).effectiveTo,
        isNotNull,
      );
      expect(
        history.where(
          (entry) =>
              entry.method == InventoryCostingMethod.batch &&
              entry.effectiveTo == null,
        ),
        hasLength(1),
      );
    },
  );

}
