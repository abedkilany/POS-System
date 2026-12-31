import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/features/dashboard/dashboard_snapshot_service.dart';
import 'package:ventio/features/reports/reports_snapshot_service.dart';
import 'package:ventio/models/purchase.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/tax_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Purchase _purchaseFixture(
  String id,
  DateTime date,
  double unitCost, {
  double quantity = 1,
  String sourceId = '',
  String status = 'Received',
  DateTime? deletedAt,
}) {
  return Purchase(
    id: id,
    purchaseNo: 'PO-$id',
    supplierId: 'audit-report-supplier',
    supplierName: 'Audit report supplier',
    date: date,
    status: status,
    paymentMethod: 'Credit',
    paymentStatus: 'credit',
    documentType: sourceId.isEmpty ? 'purchase' : 'purchase_return',
    sourcePurchaseId: sourceId,
    sourcePurchaseNo: sourceId.isEmpty ? '' : 'PO-$sourceId',
    deletedAt: deletedAt,
    items: [
      PurchaseItem(
        lineId: '$id-line',
        sourceLineId: sourceId.isEmpty ? '' : '$sourceId-line',
        productId: 'audit-report-product',
        productName: 'Report fixture',
        quantity: quantity,
        unitCost: unitCost,
      ),
    ],
  );
}

void main() {
  test('operational purchase summaries net returns within each report month',
      () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.initializeFoundation();
    final current = DateTime(2026, 6, 10, 12);
    final previous = DateTime(2026, 5, 20, 12);

    // These dated documents isolate read-model aggregation. Posting and
    // inventory movement are exercised by the separate return workflow suite.
    final documents = [
      _purchaseFixture('june-receipt', current, 200, quantity: 5),
      _purchaseFixture('june-return', current, 200, sourceId: 'june-receipt'),
      _purchaseFixture('may-receipt', previous, 50, quantity: 6),
      _purchaseFixture('may-return', previous, 50, sourceId: 'may-receipt'),
      _purchaseFixture('june-cancelled', current, 125, status: 'Cancelled'),
      _purchaseFixture('june-deleted', current, 175, deletedAt: current),
    ].map((purchase) => purchase.toJson()).toList();
    await BusinessSqliteStore.upsertEntityPayloads(
      db,
      BusinessSqliteStore.purchasesKey,
      documents,
    );
    await BusinessSqliteStore.refreshDailyMetrics(db);
    final metrics = await db.customSelect(
      'SELECT metric_date, purchases_total FROM daily_metrics ORDER BY metric_date',
    ).get();
    final june = await BusinessSqliteStore.buildReportsSummary(
      db,
      reference: current,
    );
    final may = await BusinessSqliteStore.buildReportsSummary(
      db,
      reference: previous,
    );
    final dashboard = await BusinessSqliteStore.buildDashboardSummary(
      db,
      reference: current,
    );
    final dashboardFallback = DashboardSnapshotService.computeSnapshotForTesting(
      {
        'reference': current.toIso8601String(),
        'purchasesJson': jsonEncode(documents),
      },
    );
    // Neither cancelled nor deleted documents contribute. The independent
    // month totals are 1000 - 200 and 300 - 50; the dashboard is all-time.
    expect(
      {
        'daily purchase totals': {
          for (final row in metrics)
            row.read<String>('metric_date'): row.read<double>('purchases_total'),
        },
        'June operational report': june['monthPurchases'],
        'May operational report': may['monthPurchases'],
        'all-time dashboard': dashboard['totalPurchasesAmount'],
        'all-time dashboard fallback': dashboardFallback['totalPurchasesAmount'],
      },
      {
        'daily purchase totals': {'2026-05-20': 250.0, '2026-06-10': 800.0},
        'June operational report': 800.0,
        'May operational report': 250.0,
        'all-time dashboard': 1050.0,
        'all-time dashboard fallback': 1050.0,
      },
    );
  });

  test('USD-reference sales and profit agree across USD and LBP invoices',
      () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    addTearDown(db.close);
    await db.initializeFoundation();
    final reference = DateTime(2026, 6, 10, 12);
    final sales = [
      Sale(
        id: 'audit-r51-usd',
        invoiceNo: 'AUD-R51-USD',
        customerName: 'USD credit customer',
        date: reference,
        status: 'Credit',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        discount: 0,
        transactionAmount: 20,
        baseAmount: 20,
        items: const [
          SaleItem(
            productId: 'audit-r51-usd-product',
            productName: 'USD item',
            quantity: 1,
            unitPrice: 20,
            unitCost: 8,
          ),
        ],
      ),
      Sale(
        id: 'audit-r51-lbp',
        invoiceNo: 'AUD-R51-LBP',
        customerName: 'LBP credit customer',
        date: reference,
        status: 'Credit',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        invoiceCurrency: 'LBP',
        paymentCurrency: 'LBP',
        exchangeRateAtInvoice: 90000,
        discount: 0,
        transactionAmount: 2700000,
        baseAmount: 30,
        items: const [
          SaleItem(
            productId: 'audit-r51-lbp-product',
            productName: 'LBP item',
            quantity: 2,
            unitPrice: 15,
            unitCost: 6,
          ),
        ],
      ),
    ].map((sale) => sale.toJson()).toList();
    await BusinessSqliteStore.upsertEntityPayloads(
      db,
      BusinessSqliteStore.salesKey,
      sales,
    );
    final report = await BusinessSqliteStore.buildReportsSummary(
      db,
      reference: reference,
    );
    final dashboard = await BusinessSqliteStore.buildDashboardSummary(
      db,
      reference: reference,
    );
    final fallback = DashboardSnapshotService.computeSnapshotForTesting({
      'reference': reference.toIso8601String(),
      'salesJson': jsonEncode(sales),
    });
    final metrics = await db.customSelect(
      'SELECT sales_total, sales_profit, sales_count FROM daily_metrics',
    ).getSingle();
    // At LBP 90,000/USD, LBP 2,700,000 contributes $30 alongside $20.
    // Frozen costs total $8 + 2 × $6, leaving $30 gross profit.
    expect(
      {
        'daily metrics': metrics.data,
        'operational report': (report['todaySales'], report['monthSales']),
        'dashboard today':
            (dashboard['todaySalesTotal'], dashboard['todayProfitTotal']),
        'dashboard 30 days':
            (dashboard['salesSince30Days'], dashboard['profitSince30Days']),
        'dashboard fallback today':
            (fallback['todaySalesTotal'], fallback['todayProfitTotal']),
        'dashboard fallback 30 days':
            (fallback['salesSince30Days'], fallback['profitSince30Days']),
      },
      {
        'daily metrics': {
          'sales_total': 50.0,
          'sales_profit': 30.0,
          'sales_count': 2,
        },
        'operational report': (50.0, 50.0),
        'dashboard today': (50.0, 30.0),
        'dashboard 30 days': (50.0, 30.0),
        'dashboard fallback today': (50.0, 30.0),
        'dashboard fallback 30 days': (50.0, 30.0),
      },
    );
  });

  test(
    'AUD-T01C-M01-W2-RPT017-REVERSAL populated report metrics consume a linked sale cancellation',
    () async {
      final store = await support.readyPhase5SqliteStore();
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);
      final db = SqliteMigrationManager.database!;
      const productId = 'audit-r57-product';
      const customerId = 'audit-r57-customer';
      await store.catalog.addOrUpdateProduct(
        support
            .phase5Product(id: productId, code: 'AUD-R57', stock: 0, cost: 4)
            .copyWith(taxProfileId: TaxProfile.exemptId),
      );
      final purchase = await store.commerce.createPurchase(
        supplierId: 'audit-r57-supplier',
        supplierName: 'Audit metrics supplier',
        receiveNow: true,
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const [
          PurchaseItem(
            productId: productId,
            productName: 'Coffee',
            quantity: 5,
            unitCost: 4,
          ),
        ],
      );
      final warm = await BusinessSqliteStore.buildReportsSummary(
        db,
        reference: purchase.date,
      );
      expect(warm['monthPurchases'], 20);
      expect(warm['monthSales'], 0);
      expect(
        await db.customSelect('SELECT metric_date FROM daily_metrics').get(),
        isNotEmpty,
      );

      final sale = await store.commerce.createSale(
        customerId: customerId,
        customerName: 'Audit metrics customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        items: const [
          SaleItem(
            productId: productId,
            productName: 'Coffee',
            quantity: 2,
            unitPrice: 10,
          ),
        ],
      );
      const service = ReportsSnapshotService();
      final afterSale = await service.summaryFor(store, now: sale.date);
      final stockAfterSale =
          await store.inventory.totalStockFromSqlite(productId);
      final profitAfterSale =
          (await AccountingService.incomeStatementReport()).netProfit;

      await BusinessSqliteStore.refreshDailyMetrics(db);
      // Prime the persisted read model with the sale before testing the
      // cancellation path. A stale zero from the first read must not mask it.
      final rebuiltSale = await BusinessSqliteStore.buildReportsSummary(
        db,
        reference: sale.date,
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.saleReverse,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.commerce.cancelSale(sale.id);
      final afterCancel = await service.summaryFor(store, now: sale.date);
      final persistedAfterCancel = await BusinessSqliteStore.buildReportsSummary(
        db,
        reference: sale.date,
      );
      final stockAfterCancel =
          await store.inventory.totalStockFromSqlite(productId);
      final profitAfterCancel =
          (await AccountingService.incomeStatementReport()).netProfit;
      await BusinessSqliteStore.refreshDailyMetrics(db);
      final rebuiltCancel = await BusinessSqliteStore.buildReportsSummary(
        db,
        reference: sale.date,
      );

      final cancelledSale = await db.customSelect(
        'SELECT id, status, deleted_at FROM sales WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(cancelledSale.read<String>('id'), sale.id);
      expect(cancelledSale.read<String>('status'), 'Cancelled');
      expect(cancelledSale.read<String>('deleted_at'), '');
      final linkedJournalPair = await db.customSelect(
        '''
        SELECT original.id AS original_id, original.status AS original_status,
               reversal.id AS reversal_id,
               reversal.reference_type AS reversal_reference_type,
               reversal.reference_id AS reversal_reference_id,
               reversal.reversed_entry_id AS reversal_of_id,
               reversal.status AS reversal_status
        FROM journal_entries original
        JOIN journal_entries reversal
          ON reversal.reversed_entry_id = original.id
         AND reversal.deleted_at = ''
        WHERE original.reference_type = 'sale'
          AND original.reference_id = ?
          AND original.deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).get();
      expect(linkedJournalPair, hasLength(1));
      final journalPair = linkedJournalPair.single;
      expect(journalPair.read<String>('original_status'), 'reversed');
      expect(
        journalPair.read<String>('reversal_reference_type'),
        'sale_reversal',
      );
      expect(journalPair.read<String>('reversal_reference_id'), sale.id);
      expect(
        journalPair.read<String>('reversal_of_id'),
        journalPair.read<String>('original_id'),
      );
      expect(journalPair.read<String>('reversal_status'), 'posted');
      final originalLines = await db.customSelect(
        '''
        SELECT account_id, debit, credit FROM journal_lines
        WHERE entry_id = ? ORDER BY line_no
        ''',
        variables: <Variable<Object>>[
          Variable<String>(journalPair.read<String>('original_id')),
        ],
      ).get();
      final reversalLines = await db.customSelect(
        '''
        SELECT account_id, debit, credit FROM journal_lines
        WHERE entry_id = ? ORDER BY line_no
        ''',
        variables: <Variable<Object>>[
          Variable<String>(journalPair.read<String>('reversal_id')),
        ],
      ).get();
      expect(originalLines, isNotEmpty);
      expect(reversalLines, hasLength(originalLines.length));
      for (var index = 0; index < originalLines.length; index += 1) {
        expect(
          reversalLines[index].read<String>('account_id'),
          originalLines[index].read<String>('account_id'),
        );
        expect(
          (reversalLines[index].read<num>('debit')).toDouble(),
          (originalLines[index].read<num>('credit')).toDouble(),
        );
        expect(
          (reversalLines[index].read<num>('credit')).toDouble(),
          (originalLines[index].read<num>('debit')).toDouble(),
        );
      }

      final customer = await db.customSelect(
        '''
        SELECT debit, credit FROM account_transactions
        WHERE account_type = 'customer' AND account_id = ?
          AND reference_id = ? AND deleted_at = ''
        ORDER BY debit DESC
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(customerId),
          Variable<String>(sale.id),
        ],
      ).get();
      final cash = await db.customSelect(
        '''
        SELECT id FROM cash_ledger_transactions
        WHERE store_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[
          Variable<String>(store.runtime.identity.storeId),
        ],
      ).get();

      expect(
        {
          'live sales after post':
              (afterSale['todaySales'], afterSale['monthSales']),
          'rebuilt sales after post':
              (rebuiltSale['todaySales'], rebuiltSale['monthSales']),
          'live sales after cancel':
              (afterCancel['todaySales'], afterCancel['monthSales']),
          'SQLite sales after cancel': (
            persistedAfterCancel['todaySales'],
            persistedAfterCancel['monthSales'],
          ),
          'rebuilt sales after cancel':
              (rebuiltCancel['todaySales'], rebuiltCancel['monthSales']),
          'warehouse quantities': (stockAfterSale, stockAfterCancel),
          'GL profit': (profitAfterSale, profitAfterCancel),
          'customer movements': customer
              .map((row) => (row.read<double>('debit'), row.read<double>('credit')))
              .toList(),
          'cash movements': cash.length,
        },
        {
          'live sales after post': (20.0, 20.0),
          'rebuilt sales after post': (20.0, 20.0),
          'live sales after cancel': (0.0, 0.0),
          'SQLite sales after cancel': (0.0, 0.0),
          'rebuilt sales after cancel': (0.0, 0.0),
          'warehouse quantities': (3.0, 5.0),
          'GL profit': (12.0, 0.0),
          'customer movements': [(20.0, 0.0), (0.0, 20.0)],
          'cash movements': 0,
        },
      );
    },
  );
}
