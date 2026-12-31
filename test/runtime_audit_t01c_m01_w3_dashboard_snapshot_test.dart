import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/dashboard/dashboard_snapshot_service.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-AUX079-NORMAL
  // AUD-T01C-M01-W3-AUX079-PHYSICAL_READS_WRITES
  // AUD-T01C-M01-W3-AUX079-CROSS_MODULE
  test('dashboard snapshot reflects a posted sale and persists the same summary',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm01-w3-aux079-product';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-AUX079',
        name: 'M01 W3 dashboard product',
        stock: 5,
        price: 20,
        cost: 8,
      ),
    );
    final sale = await store.commerce.createSale(
      customerName: 'M01 W3 dashboard customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: productId,
          productName: 'M01 W3 dashboard product',
          unitPrice: 20,
          quantity: 1,
        ),
      ],
    );

    final dashboard = const DashboardSnapshotService();
    final state = await dashboard.buildState(store, now: sale.date);
    expect(state.todaySalesTotal, 20);
    expect(state.todayInvoiceCount, 1);

    final db = SqliteMigrationManager.database!;
    final persistedSale = await db.customSelect(
      'SELECT total, status FROM sales WHERE id = ? AND deleted_at = \'\'',
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    expect(persistedSale.read<double>('total'), 20);
    expect(persistedSale.read<String>('status'), 'paid');

    final cacheRow = await db.customSelect(
      "SELECT value FROM settings WHERE key = 'dashboard_snapshot_summary_v2'",
    ).getSingle();
    final cache = jsonDecode(cacheRow.read<String>('value')) as Map;
    expect(cache['storeId'], store.runtime.identity.storeId);
    expect((cache['summary'] as Map)['todaySalesTotal'], 20);
    expect((cache['summary'] as Map)['todayInvoiceCount'], 1);
  });

  // AUD-T01C-M01-W3-AUX079-FAILURE-ATOMICITY
  test('failed dashboard cache refresh preserves the prior snapshot and sales',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm01-w3-aux079-atomic-product';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-AUX079-ATOMIC',
        name: 'M01 W3 atomic dashboard product',
        stock: 5,
        price: 20,
        cost: 8,
      ),
    );
    final firstSale = await store.commerce.createSale(
      customerName: 'M01 W3 atomic dashboard customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: productId,
          productName: 'M01 W3 atomic dashboard product',
          unitPrice: 20,
          quantity: 1,
        ),
      ],
    );
    const dashboard = DashboardSnapshotService();
    await dashboard.buildState(store, now: firstSale.date);

    final db = SqliteMigrationManager.database!;
    final beforeCache = await db.customSelect(
      "SELECT value FROM settings "
      "WHERE key = 'dashboard_snapshot_summary_v2'",
    ).getSingle();
    final beforeCacheValue = beforeCache.read<String>('value');
    final secondSale = await store.commerce.createSale(
      customerName: 'M01 W3 atomic dashboard customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: productId,
          productName: 'M01 W3 atomic dashboard product',
          unitPrice: 20,
          quantity: 1,
        ),
      ],
    );
    await db.customStatement('''
      CREATE TRIGGER m01_w3_reject_dashboard_cache_update
      BEFORE INSERT ON settings
      WHEN NEW.key = 'dashboard_snapshot_summary_v2'
      BEGIN
        SELECT RAISE(ABORT, 'M01 W3 injected dashboard cache failure');
      END
    ''');

    await expectLater(
      dashboard.buildState(store, now: secondSale.date),
      throwsA(
        predicate<Object>(
          (error) =>
              error.toString().contains('M01 W3 injected dashboard cache failure'),
        ),
      ),
    );

    final persistedSales = await db.customSelect(
      "SELECT COUNT(*) AS count, COALESCE(SUM(total), 0) AS total FROM sales "
      "WHERE customer_name = 'M01 W3 atomic dashboard customer' "
      "AND deleted_at = ''",
    ).getSingle();
    expect(persistedSales.read<int>('count'), 2);
    expect(persistedSales.read<double>('total'), 40);
    final afterCache = await db.customSelect(
      "SELECT value FROM settings "
      "WHERE key = 'dashboard_snapshot_summary_v2'",
    ).getSingle();
    expect(afterCache.read<String>('value'), beforeCacheValue);
    final savedPriorCache = jsonDecode(beforeCacheValue) as Map;
    expect((savedPriorCache['summary'] as Map)['todaySalesTotal'], 20);
  });
}
