import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/reports/reports_snapshot_service.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-A01-W2-RPT017-BOUNDARY next-month reference excludes prior-month operational activity',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      expect(LocalDatabaseService.canQueryBusinessSqlite, isTrue);
      const productId = 'r17-rpt017-boundary-product';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'R17-RPT017-BOUNDARY',
        name: 'R17 boundary fixture',
        stock: 0,
        cost: 4,
      ));
      final sale = await store.commerce.createSale(
        customerName: 'R17 boundary customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'R17 boundary fixture',
            quantity: 2,
            unitPrice: 17,
          ),
        ],
      );
      await BusinessSqliteStore.refreshDailyMetrics(db);
      final metricBefore = (await db.customSelect(
        'SELECT metric_date, sales_total, sales_count FROM daily_metrics '
        'WHERE metric_date = ?',
        variables: <Variable<Object>>[
          Variable<String>(sale.date.toLocal().toIso8601String().substring(0, 10)),
        ],
      ).getSingle());
      final saleBefore = await db.customSelect(
        'SELECT id, document_date, status, deleted_at FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final reference = DateTime(sale.date.year, sale.date.month + 1, 1);

      // ReportsPage calls this same snapshot service with its local current
      // date. The next-month boundary deliberately places this sale outside
      // both the selected day and month half-open windows.
      final summary = await ReportsSnapshotService().summaryFor(
        store,
        now: reference,
      );

      expect(summary['reference'], reference.toIso8601String());
      expect(summary['todaySales'], 0);
      expect(summary['monthSales'], 0);
      expect(summary['monthPurchases'], 0);
      expect(summary['todayCashIn'], 0);
      expect(summary['todayCashOut'], 0);

      final metricAfter = await db.customSelect(
        'SELECT metric_date, sales_total, sales_count FROM daily_metrics '
        'WHERE metric_date = ?',
        variables: <Variable<Object>>[
          Variable<String>(sale.date.toLocal().toIso8601String().substring(0, 10)),
        ],
      ).getSingle();
      final saleAfter = await db.customSelect(
        'SELECT id, document_date, status, deleted_at FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(metricAfter.data, metricBefore.data);
      expect(saleAfter.data, saleBefore.data);
      expect(saleAfter.read<String>('id'), sale.id);
    },
  );
}
