import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/reports/reports_snapshot_service.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-RPT017-CONC concurrent operational summary requests agree with SQLite sources',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      const productId = 'm01-w2-rpt017-summary-product';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M01-W2-RPT017',
        name: 'M01 W2 operational summary fixture',
        stock: 0,
        cost: 5,
      ));
      final purchase = await store.commerce.createPurchase(
        supplierId: 'm01-w2-rpt017-supplier',
        supplierName: 'M01 W2 operational summary supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: productId,
            productName: 'M01 W2 operational summary fixture',
            quantity: 3,
            unitCost: 5,
          ),
        ],
      );
      final sale = await store.commerce.createSale(
        customerName: 'M01 W2 operational summary customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W2 operational summary fixture',
            quantity: 2,
            unitPrice: 12,
          ),
        ],
      );
      final expense = Expense(
        id: 'm01-w2-rpt017-expense',
        title: 'M01 W2 operational summary expense',
        category: 'operations',
        amount: 9,
        date: sale.date,
        notes: 'Fixed report summary fixture',
        status: 'Posted',
        createdAt: sale.date,
        updatedAt: sale.date,
      );
      await BusinessSqliteStore.upsertEntityPayloads(
        database,
        BusinessSqliteStore.expensesKey,
        <Map<String, dynamic>>[expense.toJson()],
      );
      await BusinessSqliteStore.refreshDailyMetrics(database);

      final reference = sale.date;
      final metricDate = DateTime(
        reference.year,
        reference.month,
        reference.day,
      ).toIso8601String().substring(0, 10);
      final sourceSales = await database.customSelect(
        '''
        SELECT COALESCE(SUM(COALESCE(si.unit_price * si.quantity, 0)), 0)
          AS total
        FROM sales s
        LEFT JOIN sale_items si ON si.sale_id = s.id
        WHERE s.id = ? AND s.deleted_at = ''
          AND lower(s.status) NOT IN ('cancelled', 'returned')
        ''',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      final sourcePurchases = await database.customSelect(
        '''
        SELECT COALESCE(SUM(COALESCE(pi.quantity * pi.unit_cost, 0)), 0)
          AS total
        FROM purchases p
        LEFT JOIN purchase_items pi ON pi.purchase_id = p.id
        WHERE p.id = ? AND p.deleted_at = ''
          AND lower(p.status) NOT IN ('cancelled', 'returned')
        ''',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final sourceExpense = await database.customSelect(
        '''
        SELECT amount FROM expenses
        WHERE id = ? AND deleted_at = '' AND lower(expense_status) = 'posted'
        ''',
        variables: <Variable<Object>>[Variable<String>(expense.id)],
      ).getSingle();
      final metricsBefore = await database.customSelect(
        'SELECT * FROM daily_metrics ORDER BY metric_date',
      ).get();
      final salesBefore = await database.customSelect(
        'SELECT * FROM sales ORDER BY id',
      ).get();
      final saleItemsBefore = await database.customSelect(
        'SELECT * FROM sale_items ORDER BY id',
      ).get();
      final purchasesBefore = await database.customSelect(
        'SELECT * FROM purchases ORDER BY id',
      ).get();
      final purchaseItemsBefore = await database.customSelect(
        'SELECT * FROM purchase_items ORDER BY id',
      ).get();
      final expensesBefore = await database.customSelect(
        'SELECT * FROM expenses ORDER BY id',
      ).get();
      final metric = metricsBefore.singleWhere(
        (row) => row.read<String>('metric_date') == metricDate,
      );

      const reports = ReportsSnapshotService();
      final summaries = await Future.wait<Map<String, Object?>>(
        <Future<Map<String, Object?>>>[
          reports.summaryFor(store, now: reference),
          reports.summaryFor(store, now: reference),
        ],
      );

      expect(summaries, hasLength(2));
      expect(summaries[1], equals(summaries[0]));
      final sourceSalesTotal = (sourceSales.data['total'] as num).toDouble();
      final sourcePurchasesTotal =
          (sourcePurchases.data['total'] as num).toDouble();
      final sourceExpenseTotal =
          (sourceExpense.data['amount'] as num).toDouble();
      expect(sourceSalesTotal, 24);
      expect(sourcePurchasesTotal, 15);
      expect(sourceExpenseTotal, 9);
      expect((metric.data['sales_total'] as num).toDouble(), sourceSalesTotal);
      expect(
        (metric.data['purchases_total'] as num).toDouble(),
        sourcePurchasesTotal,
      );
      expect(
        (metric.data['expenses_total'] as num).toDouble(),
        sourceExpenseTotal,
      );
      for (final summary in summaries) {
        expect(summary['todaySales'], sourceSalesTotal);
        expect(summary['monthSales'], sourceSalesTotal);
        expect(summary['monthPurchases'], sourcePurchasesTotal);
        expect(summary['totalExpenses'], sourceExpenseTotal);
      }

      final metricsAfter = await database.customSelect(
        'SELECT * FROM daily_metrics ORDER BY metric_date',
      ).get();
      final salesAfter = await database.customSelect(
        'SELECT * FROM sales ORDER BY id',
      ).get();
      final saleItemsAfter = await database.customSelect(
        'SELECT * FROM sale_items ORDER BY id',
      ).get();
      final purchasesAfter = await database.customSelect(
        'SELECT * FROM purchases ORDER BY id',
      ).get();
      final purchaseItemsAfter = await database.customSelect(
        'SELECT * FROM purchase_items ORDER BY id',
      ).get();
      final expensesAfter = await database.customSelect(
        'SELECT * FROM expenses ORDER BY id',
      ).get();
      expect(
        metricsAfter.map((row) => row.data),
        metricsBefore.map((row) => row.data),
      );
      expect(
        salesAfter.map((row) => row.data),
        salesBefore.map((row) => row.data),
      );
      expect(
        saleItemsAfter.map((row) => row.data),
        saleItemsBefore.map((row) => row.data),
      );
      expect(
        purchasesAfter.map((row) => row.data),
        purchasesBefore.map((row) => row.data),
      );
      expect(
        purchaseItemsAfter.map((row) => row.data),
        purchaseItemsBefore.map((row) => row.data),
      );
      expect(
        expensesAfter.map((row) => row.data),
        expensesBefore.map((row) => row.data),
      );
    },
  );
}
