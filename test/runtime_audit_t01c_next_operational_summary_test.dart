import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/features/reports/reports_snapshot_service.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

String _source(String path) => File(path).readAsStringSync();

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('RPT-017 page uses its existing local-day snapshot and exposes no range UI', () {
    final page = _source('lib/features/reports/reports_page.dart');
    expect(page, contains('final reference = DateTime.now().toLocal();'));
    expect(page, contains('_service.summaryFor(store, now: reference)'));
    expect(page, contains('SimpleReportPdfService.printReport('));
    expect(page, contains('lines: ['));
    expect(page, isNot(contains('showDateRangePicker')));
    expect(page, isNot(contains('DateTimeRange')));
  });

  test('RPT-017 snapshot keeps adjacent day and month cutoffs separate', () async {
    final fixture = await M03Fixture.open();
    final db = fixture.database;
    expect(LocalDatabaseService.canQueryBusinessSqlite, isTrue);
    final june = DateTime(2026, 6, 30);
    final july = DateTime(2026, 7, 1);

    Future<void> seedSale(String id, DateTime date, double price) =>
        BusinessSqliteStore.upsertEntityPayload(
          db,
          BusinessSqliteStore.salesKey,
          <String, dynamic>{
            'id': id,
            'invoiceNo': id,
            'customerName': 'Report cutoff fixture',
            'date': date.toIso8601String(),
            'status': 'Paid',
            'items': [
              <String, dynamic>{
                'productId': 'rpt017-product',
                'productName': 'Report cutoff product',
                'unitPrice': price,
                'quantity': 1,
                'unitName': 'pcs',
                'conversionToBase': 1,
              },
            ],
          },
        );

    await seedSale('rpt017-last-june-sale', DateTime(2026, 6, 30, 23, 59), 34);
    await seedSale('rpt017-first-july-sale', july, 11);
    await BusinessSqliteStore.refreshDailyMetrics(db);
    Future<List<Map<String, Object?>>> sourceRows() async =>
        (await db.customSelect('SELECT * FROM sales ORDER BY id').get())
            .map((row) => row.data)
            .toList();

    final before = await sourceRows();
    expect(before, hasLength(2));
    const service = ReportsSnapshotService();
    final juneSummary = await service.summaryFor(fixture.store, now: june);
    final julySummary = await service.summaryFor(fixture.store, now: july);
    expect(juneSummary['reference'], june.toIso8601String());
    expect(juneSummary['todaySales'], 34);
    expect(juneSummary['monthSales'], 34);
    expect(julySummary['reference'], july.toIso8601String());
    expect(julySummary['todaySales'], 11);
    expect(julySummary['monthSales'], 11);
    expect(service.peekSummary(fixture.store, now: june), juneSummary);
    expect(service.peekSummary(fixture.store, now: july), julySummary);
    expect(await sourceRows(), before);
  });

  test('RPT-017 snapshot cache is keyed by its supplied reference day', () {
    final source = _source('lib/features/reports/reports_snapshot_service.dart');
    expect(source, contains("'\${reference.year}-\${reference.month}-\${reference.day}'"));
    expect(source, contains('final today = DateTime(reference.year, reference.month, reference.day);'));
    expect(source, contains("'reference': reference.toIso8601String()"));
  });
}
