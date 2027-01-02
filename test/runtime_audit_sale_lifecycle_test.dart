import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/features/dashboard/dashboard_snapshot_service.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<AppStore> _seed() async {
  final store = await support.readyPhase5SqliteStore();
  await store.catalog.addOrUpdateProduct(support.phase5Product(
    id: 'audit-product', code: 'AUD-P', stock: 0, price: 10, cost: 4));
  await store.commerce.createPurchase(supplierId: 'audit-supplier',
    supplierName: 'Audit supplier', receiveNow: true, paymentMethod: 'Credit',
    paymentStatus: 'credit', items: const [
      PurchaseItem(productId: 'audit-product', productName: 'Coffee',
        quantity: 10, unitCost: 4)
    ]);
  return store;
}

Future<Sale> _sale(AppStore store) => store.commerce.createSale(
  customerId: 'audit-customer', customerName: 'Audit customer',
  paymentMethod: 'Credit', paymentStatus: 'credit', items: const [
    SaleItem(productId: 'audit-product', productName: 'Coffee',
      quantity: 6, unitPrice: 10)
  ]);

Future<List<Map<String, Object?>>> _journal(String type, String id) async {
  final rows = await SqliteMigrationManager.database!.customSelect("""
    SELECT jl.account_id, jl.debit, jl.credit FROM journal_lines jl
    JOIN journal_entries je ON je.id = jl.entry_id
    WHERE je.reference_type = ? AND je.reference_id = ?
      AND je.status = 'posted' AND je.deleted_at = ''
  """, variables: <Variable<Object>>[Variable<String>(type), Variable<String>(id)]).get();
  return rows.map((r) => Map<String, Object?>.from(r.data)).toList();
}

Future<Map<String, List<Map<String, Object?>>>> _snapshot() async {
  final db = SqliteMigrationManager.database!;
  final result = <String, List<Map<String, Object?>>>{};
  for (final table in ['sales', 'sale_items', 'stock_movements',
    'warehouse_inventory', 'inventory_batch_balances', 'journal_entries',
    'journal_lines', 'account_transactions', 'sync_queue']) {
    result[table] = (await db.customSelect('SELECT * FROM $table ORDER BY rowid').get())
      .map((r) => Map<String, Object?>.from(r.data)).toList();
  }
  return result;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('partial returns restore original cost and reject excess quantity', () async {
    final store = await _seed();
    final sale = await _sale(store);
    expect(sale.total, 60);
    expect(await store.inventory.totalStockFromSqlite('audit-product'), 4);
    final first = await store.commerce.returnSale(sale.id,
      returnedQuantities: const {'audit-product': 2});
    expect(first.items.single.quantity, 2);
    expect(first.items.single.batchAllocations.single.unitCost, 4);
    expect(await store.inventory.totalStockFromSqlite('audit-product'), 6);
    final firstLines = await _journal('sale_return', first.id);
    expect(firstLines, isNotEmpty);
    expect(firstLines.fold<double>(0, (n, r) => n + (r['debit'] as num).toDouble()),
      closeTo(firstLines.fold<double>(0, (n, r) => n + (r['credit'] as num).toDouble()), 0.0001));
    final before = await _snapshot();
    await expectLater(store.commerce.returnSale(sale.id,
      returnedQuantities: const {'audit-product': 5}), throwsArgumentError);
    expect(await _snapshot(), before);
    final last = await store.commerce.returnSale(sale.id,
      returnedQuantities: const {'audit-product': 4});
    expect(last.items.single.quantity, 4);
    expect(await store.inventory.totalStockFromSqlite('audit-product'), 10);
    expect(store.commerce.sales.singleWhere((s) => s.id == sale.id).status, 'Returned');
    await store.accounting.refreshFromSqlite();
    expect(store.accounting.accountBalance('customer', 'audit-customer'), closeTo(0, 0.0001));
  });

  test('cancel sale restores stock once and retains journal reversal history', () async {
    final store = await _seed();
    final sale = await _sale(store);
    await store.commerce.cancelSale(sale.id);
    expect(await store.inventory.totalStockFromSqlite('audit-product'), 10);
    final db = SqliteMigrationManager.database!;
    final rows = await db.customSelect("""
      SELECT je.id, je.reversed_entry_id, jl.account_id, jl.debit, jl.credit
      FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
      WHERE je.deleted_at = '' AND je.status IN ('posted', 'reversed')
        AND (je.reference_type = 'sale' AND je.reference_id = ?
          OR je.reversed_entry_id IN (
            SELECT id FROM journal_entries WHERE reference_type = 'sale' AND reference_id = ?))
    """, variables: <Variable<Object>>[Variable<String>(sale.id), Variable<String>(sale.id)]).get();
    expect(rows, isNotEmpty);
    final net = <String, double>{};
    for (final r in rows) {
      final id = r.data['account_id'].toString();
      net[id] = (net[id] ?? 0) + (r.data['debit'] as num).toDouble()
        - (r.data['credit'] as num).toDouble();
    }
    expect(net.values.every((v) => v.abs() < 0.0001), isTrue);
    await store.commerce.cancelSale(sale.id);
    expect(await store.inventory.totalStockFromSqlite('audit-product'), 10);
  });

  test('failed sale journal rolls back stock and document writes', () async {
    final store = await _seed();
    final db = SqliteMigrationManager.database!;
    final before = await _snapshot();
    await db.customStatement("""
      CREATE TEMP TRIGGER audit_fail_sale BEFORE INSERT ON journal_entries
      WHEN NEW.reference_type = 'sale'
      BEGIN SELECT RAISE(ABORT, 'audit injected failure'); END
    """);
    try {
      await expectLater(_sale(store), throwsA(anything));
      expect(await _snapshot(), before);
      expect(await store.inventory.totalStockFromSqlite('audit-product'), 10);
    } finally {
      await db.customStatement('DROP TRIGGER audit_fail_sale');
    }
    final sale = await _sale(store);
    expect(sale.total, 60);
    expect(await store.inventory.totalStockFromSqlite('audit-product'), 4);
  });

  test('sale create event failure rolls back posted sale and stock before retry', () async {
    final store = await _seed();
    final db = SqliteMigrationManager.database!;
    final before = await _snapshot();
    await db.customStatement('''
      CREATE TEMP TRIGGER audit_fail_sale_create_event
      BEFORE INSERT ON sync_events
      WHEN NEW.entity_type = 'sale' AND NEW.operation = 'create'
      BEGIN SELECT RAISE(ABORT, 'audit injected sale create event failure'); END
    ''');
    try {
      await expectLater(_sale(store), throwsA(anything));
      expect(await _snapshot(), before);
      final events = await db.customSelect(
        "SELECT COUNT(*) AS count FROM sync_events WHERE entity_type = 'sale'",
      ).getSingle();
      expect((events.data['count'] as num).toInt(), 0);
      expect(await store.inventory.totalStockFromSqlite('audit-product'), 10);
    } finally {
      await db.customStatement('DROP TRIGGER audit_fail_sale_create_event');
    }
    final sale = await _sale(store);
    expect(sale.total, 60);
    expect(await store.inventory.totalStockFromSqlite('audit-product'), 4);
  });

  test('daily metrics apply an invoice discount once across multiple lines (R04)', () async {
    final store = await _seed();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'audit-p2', code: 'AUD-P2', stock: 0, price: 10, cost: 4));
    await store.commerce.createPurchase(supplierId: 'audit-s', supplierName: 'Audit supplier',
      receiveNow: true, paymentMethod: 'Credit', paymentStatus: 'credit',
      items: const [PurchaseItem(productId: 'audit-p2', productName: 'Second',
        quantity: 2, unitCost: 4)]);
    final sale = await store.commerce.createSale(customerId: 'audit-c',
      customerName: 'Audit customer', paymentMethod: 'Credit', paymentStatus: 'credit',
      discount: 2, items: const [
        SaleItem(productId: 'audit-product', productName: 'Coffee', quantity: 1, unitPrice: 10),
        SaleItem(productId: 'audit-p2', productName: 'Second', quantity: 1, unitPrice: 10)
      ]);
    final db = SqliteMigrationManager.database!;
    await BusinessSqliteStore.refreshDailyMetrics(db);
    final day = sale.date.toIso8601String().substring(0, 10);
    final row = await db.customSelect(
      'SELECT sales_total, sales_count FROM daily_metrics WHERE metric_date = ?',
      variables: <Variable<Object>>[Variable<String>(day)]).getSingle();
    final snapshot = DashboardSnapshotService.computeSnapshotForTesting(<String, Object?>{
      'reference': sale.date.toIso8601String(), 'productsJson': '[]',
      'salesJson': jsonEncode([sale.toJson()]), 'purchasesJson': '[]',
      'expensesJson': '[]', 'stockMovementsJson': '[]',
      'accountTransactionsJson': '[]', 'syncQueueJson': '[]'
    });
    // The independent oracle is the sum of the two lines minus one invoice discount.
    expect((row.data['sales_total'] as num).toDouble(), closeTo(18, 0.0001));
    expect((row.data['sales_count'] as num).toInt(), 1);
    expect(snapshot['todaySalesTotal'], closeTo(18, 0.0001));
  });
}
