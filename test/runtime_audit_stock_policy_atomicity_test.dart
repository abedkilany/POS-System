import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _seedDeniedStockSale() async {
  final store = await support.readyPhase5SqliteStore();
  await store.runtime.updateStoreProfile(
    store.runtime.profile.copyWith(allowNegativeStock: false),
  );
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: 'audit-atomic-policy',
      code: 'AUD-ATOMIC-POL',
      stock: 0,
      price: 10,
      cost: 4,
    ),
  );
  await store.commerce.createPurchase(
    supplierId: 'audit-policy-supplier',
    supplierName: 'Audit policy supplier',
    receiveNow: true,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    items: const <PurchaseItem>[
      PurchaseItem(
        productId: 'audit-atomic-policy',
        productName: 'Policy product',
        quantity: 2,
        unitCost: 4,
      ),
    ],
  );
  return store;
}

Future<Map<String, List<Map<String, Object?>>>> _snapshot() async {
  final db = SqliteMigrationManager.database!;
  final result = <String, List<Map<String, Object?>>>{};
  for (final table in <String>[
    'sales',
    'sale_items',
    'customers',
    'products',
    'stock_movements',
    'warehouse_inventory',
    'inventory_batch_balances',
    'inventory_batches',
    'product_costs',
    'inventory_cost_layers',
    'inventory_stock_deficits',
    'journal_entries',
    'journal_lines',
    'account_transactions',
    'cash_ledger_transactions',
    'sync_queue',
  ]) {
    final rows = await db.customSelect('SELECT * FROM $table ORDER BY rowid').get();
    result[table] = rows
        .map((row) => Map<String, Object?>.from(row.data))
        .toList(growable: false);
  }
  return result;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'denied negative-stock sale leaves documents, stock, accounting, and sync unchanged',
    () async {
      final store = await _seedDeniedStockSale();
      final before = await _snapshot();

      await expectLater(
        store.commerce.createSale(
          customerId: 'audit-policy-customer',
          customerName: 'Audit policy customer',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <SaleItem>[
            SaleItem(
              productId: 'audit-atomic-policy',
              productName: 'Policy product',
              quantity: 3,
              unitPrice: 10,
            ),
          ],
        ),
        throwsA(anything),
      );

      expect(await _snapshot(), before);
      expect(
        await store.inventory.totalStockFromSqlite('audit-atomic-policy'),
        2,
      );
      expect(
        store.commerce.sales.where(
          (sale) => !sale.isCancelled && !sale.isDeleted,
        ),
        isEmpty,
      );
    },
  );
}
