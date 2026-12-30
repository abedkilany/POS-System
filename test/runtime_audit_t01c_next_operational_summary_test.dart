import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/reports/reports_snapshot_service.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

String _source(String path) => File(path).readAsStringSync();

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('RPT-017 page uses its existing local-day snapshot and exposes no range UI', () {
    final page = _source('lib/features/reports/reports_page.dart');
    expect(page, contains('final reference = DateTime.now().toLocal();'));
    expect(page, contains('_service.summaryFor(store, now: reference)'));
    expect(page, contains('SimpleReportPdfService.printReport('));
    expect(page, contains('lines: ['));
    expect(page, isNot(contains('showDateRangePicker')));
    expect(page, isNot(contains('DateTimeRange')));
  });

  test('RPT-017 snapshot uses the supplied local-day cutoff without mutating source rows', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    expect(LocalDatabaseService.canQueryBusinessSqlite, isTrue);
    const productId = 't01c-rpt017-boundary-product';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId,
      code: 'T01C-RPT017-BOUNDARY',
      name: 'RPT boundary fixture',
      stock: 0,
      cost: 4,
    ));
    final sale = await store.commerce.createSale(
      customerName: 'RPT boundary customer',
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <SaleItem>[
        SaleItem(
          productId: productId,
          productName: 'RPT boundary fixture',
          quantity: 2,
          unitPrice: 17,
        ),
      ],
    );
    await BusinessSqliteStore.refreshDailyMetrics(db);
    final saleBefore = await db.customSelect(
      'SELECT id, document_date, status, deleted_at FROM sales WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    final reference = DateTime(sale.date.toLocal().year, sale.date.toLocal().month + 1, 1);
    final summary = await ReportsSnapshotService().summaryFor(store, now: reference);

    expect(summary['reference'], reference.toIso8601String());
    expect(summary['todaySales'], 0);
    expect(summary['monthSales'], 0);
    expect(summary['monthPurchases'], 0);
    expect(summary['todayCashIn'], 0);
    expect(summary['todayCashOut'], 0);

    final saleAfter = await db.customSelect(
      'SELECT id, document_date, status, deleted_at FROM sales WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    expect(saleAfter.data, saleBefore.data);
    expect(saleAfter.read<String>('id'), sale.id);
  });

  test('RPT-017 snapshot cache is keyed by its supplied reference day', () {
    final source = _source('lib/features/reports/reports_snapshot_service.dart');
    expect(source, contains("'\${reference.year}-\${reference.month}-\${reference.day}'"));
    expect(source, contains('final today = DateTime(reference.year, reference.month, reference.day);'));
    expect(source, contains("'reference': reference.toIso8601String()"));
  });
}
