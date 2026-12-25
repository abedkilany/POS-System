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
}
