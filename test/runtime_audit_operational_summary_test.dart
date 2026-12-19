import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  test(
    'reports and dashboard snapshots apply an invoice discount once across multiple sale lines',
    () async {
      final db = VentioDriftDatabase(NativeDatabase.memory());
      await db.initializeFoundation();
      addTearDown(db.close);

      final reference = DateTime(2026, 6, 30, 12);
      await BusinessSqliteStore.upsertEntityPayload(
        db,
        BusinessSqliteStore.salesKey,
        <String, dynamic>{
          'id': 'audit-multiline-discount',
          'invoiceNo': 'AUD-DISCOUNT-1',
          'customerName': 'Independent discount customer',
          'customerId': 'audit-discount-customer',
          'date': reference.toIso8601String(),
          'status': 'Paid',
          'discount': 10,
          'transactionAmount': 0,
          'baseAmount': 0,
          'items': <Map<String, dynamic>>[
            <String, dynamic>{
              'productId': 'audit-discount-a',
              'productName': 'Discount item A',
              'unitPrice': 60,
              'quantity': 1,
              'unitName': 'pcs',
              'unitCost': 30,
              'conversionToBase': 1,
            },
            <String, dynamic>{
              'productId': 'audit-discount-b',
              'productName': 'Discount item B',
              'unitPrice': 40,
              'quantity': 1,
              'unitName': 'pcs',
              'unitCost': 20,
              'conversionToBase': 1,
            },
          ],
        },
      );

      // Independent arithmetic is (60 + 40) - one invoice discount of 10.
      // The expected gross profit is (60 - 30) + (40 - 20) - 10.
      final reports = await BusinessSqliteStore.buildReportsSummary(
        db,
        reference: reference,
      );
      expect(reports['todaySales'], 90);
      expect(reports['monthSales'], 90);

      final dashboard = await BusinessSqliteStore.buildDashboardSummary(
        db,
        reference: reference,
      );
      expect(dashboard['todaySalesTotal'], 90);
      expect(dashboard['todayProfitTotal'], 40);
      expect(dashboard['todayInvoiceCount'], 1);
      expect(dashboard['salesSince30Days'], 90);
      expect(dashboard['profitSince30Days'], 40);
    },
  );
}
