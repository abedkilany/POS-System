import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/reports/reports_snapshot_service.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W3-AUX083-CROSS: reports workflow rebuilds totals from persisted sales and purchases',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      const productId = 'm01-w3-aux083-cross-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-AUX083-CROSS',
          name: 'M01 W3 cross-module report product',
          stock: 8,
          price: 13,
          cost: 4,
        ),
      );
      // Keep the ReportsSnapshotService process cache key distinct from other
      // fixtures that use the same support store and calendar day.
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w3-aux083-cache-key-product',
          code: 'M01-W3-AUX083-CACHE-KEY',
          name: 'M01 W3 report cache-key product',
          stock: 0,
          price: 1,
          cost: 1,
        ),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: 'm01-w3-aux083-supplier',
        supplierName: 'M01 W3 cross-module supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W3 cross-module report product',
            quantity: 3,
            unitCost: 7,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerName: 'M01 W3 cross-module customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W3 cross-module report product',
            quantity: 2,
            unitPrice: 13,
          ),
        ],
      );

      // Force the owning report workflow through its cold daily-metrics rebuild.
      await database.customStatement('DELETE FROM daily_metrics');
      final summary = await const ReportsSnapshotService().summaryFor(
        store,
        now: sale.date,
      );

      // Derive expected values from source document rows and their persisted lines,
      // separately from the embedded daily_metrics projection.
      final persistedSaleLines = await database.customSelect(
        '''
        SELECT si.unit_price, si.quantity, s.discount
        FROM sales s
        LEFT JOIN sale_items si ON si.sale_id = s.id
        WHERE s.id = ? AND s.deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).get();
      final persistedPurchaseLines = await database.customSelect(
        '''
        SELECT pi.quantity, pi.unit_cost
        FROM purchases p
        LEFT JOIN purchase_items pi ON pi.purchase_id = p.id
        WHERE p.id = ? AND p.deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      final dailyMetrics = await database.customSelect(
        '''
        SELECT sales_total, purchases_total, sales_count
        FROM daily_metrics WHERE metric_date = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>(sale.date.toIso8601String().substring(0, 10)),
        ],
      ).getSingle();
      final saleGross = persistedSaleLines.fold<double>(
        0,
        (total, row) => total +
            ((row.data['unit_price'] as num).toDouble() *
                (row.data['quantity'] as num).toDouble()),
      );
      final persistedDiscount =
          (persistedSaleLines.first.data['discount'] as num).toDouble();
      final expectedSales =
          (saleGross - persistedDiscount).clamp(0, double.infinity).toDouble();
      final expectedPurchases = persistedPurchaseLines.fold<double>(
        0,
        (total, row) => total +
            ((row.data['quantity'] as num).toDouble() *
                (row.data['unit_cost'] as num).toDouble()),
      );

      expect(expectedSales, 26);
      expect(expectedPurchases, 21);
      expect(summary['todaySales'], expectedSales);
      expect(summary['monthPurchases'], expectedPurchases);
      expect(
        (dailyMetrics.data['sales_total'] as num).toDouble(),
        expectedSales,
      );
      expect(
        (dailyMetrics.data['purchases_total'] as num).toDouble(),
        expectedPurchases,
      );
      expect(dailyMetrics.read<int>('sales_count'), 1);
    },
  );
}
