import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _seed() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-p', code: 'AUD-P', stock: 0, price: 10, cost: 4));
  return store;
}

Future<Purchase> _purchase(AppStore store, {bool receive = false}) =>
  store.commerce.createPurchase(supplierId: 'audit-s', supplierName: 'Audit supplier',
    receiveNow: receive, paymentMethod: 'Credit', paymentStatus: 'credit',
    items: const [PurchaseItem(productId: 'audit-p', productName: 'Coffee',
      quantity: 10, unitCost: 4)]);

Future<Map<String, List<Map<String, Object?>>>> _snapshot() async {
  final db = SqliteMigrationManager.database!;
  final result = <String, List<Map<String, Object?>>>{};
  for (final table in ['purchases', 'purchase_items', 'stock_movements',
    'warehouse_inventory', 'inventory_batch_balances', 'journal_entries',
    'journal_lines', 'account_transactions', 'sync_queue']) {
    result[table] = (await db.customSelect('SELECT * FROM $table ORDER BY rowid').get())
      .map((r) => Map<String, Object?>.from(r.data)).toList();
  }
  return result;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('draft does not affect stock or ledger until received', () async {
    final store = await _seed();
    final draft = await _purchase(store);
    expect(await store.inventory.totalStockFromSqlite('audit-p'), 0);
    final db = SqliteMigrationManager.database!;
    Future<int> count() async {
      final row = await db.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'purchase' AND reference_id = ?",
        variables: <Variable<Object>>[Variable<String>(draft.id)]).getSingle();
      return (row.data['n'] as num).toInt();
    }
    expect(await count(), 0);
    await store.commerce.receivePurchase(draft.id);
    expect(await store.inventory.totalStockFromSqlite('audit-p'), 10);
    expect(await count(), 1);
    await store.commerce.receivePurchase(draft.id);
    expect(await store.inventory.totalStockFromSqlite('audit-p'), 10);
    expect(await count(), 1);
  });

  test('cancelled received purchase reverses physical quantity once', () async {
    final store = await _seed();
    final purchase = await _purchase(store, receive: true);
    expect(await store.inventory.totalStockFromSqlite('audit-p'), 10);
    await store.commerce.cancelPurchase(purchase.id, reason: 'audit cancellation');
    expect(await store.inventory.totalStockFromSqlite('audit-p'), 0);
    final after = await _snapshot();
    await store.commerce.cancelPurchase(purchase.id, reason: 'retry');
    expect(await _snapshot(), after);
  });

  test('purchase return cannot remove units already sold', () async {
    final store = await _seed();
    final purchase = await _purchase(store, receive: true);
    await store.commerce.createSale(customerId: 'audit-c', customerName: 'Audit customer',
      paymentMethod: 'Credit', paymentStatus: 'credit', items: const [
        SaleItem(productId: 'audit-p', productName: 'Coffee', quantity: 3, unitPrice: 10)
      ]);
    final before = await _snapshot();
    await expectLater(store.commerce.returnPurchase(purchase.id), throwsA(anything));
    expect(await _snapshot(), before);
    expect(await store.inventory.totalStockFromSqlite('audit-p'), 7);
  });

  test('receipt journal failure leaves draft and stock unchanged', () async {
    final store = await _seed();
    final draft = await _purchase(store);
    final db = SqliteMigrationManager.database!;
    final before = await _snapshot();
    await db.customStatement("""
      CREATE TEMP TRIGGER audit_fail_purchase BEFORE INSERT ON journal_entries
      WHEN NEW.reference_type = 'purchase'
      BEGIN SELECT RAISE(ABORT, 'audit injected failure'); END
    """);
    try {
      await expectLater(store.commerce.receivePurchase(draft.id), throwsA(anything));
      expect(await _snapshot(), before);
      expect(await store.inventory.totalStockFromSqlite('audit-p'), 0);
    } finally {
      await db.customStatement('DROP TRIGGER audit_fail_purchase');
    }
    await store.commerce.receivePurchase(draft.id);
    expect(await store.inventory.totalStockFromSqlite('audit-p'), 10);
  });
}
