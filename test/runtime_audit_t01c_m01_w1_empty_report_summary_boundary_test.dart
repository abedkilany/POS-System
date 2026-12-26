import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/reports/reports_snapshot_service.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W1-AUX083-EMPTY empty report rebuild returns zero and persists no daily metrics',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      await database.customStatement('DELETE FROM daily_metrics');

      final sourceRows = await database.customSelect('''
        SELECT
          (SELECT COUNT(*) FROM sales WHERE deleted_at = '') AS sales,
          (SELECT COUNT(*) FROM purchases WHERE deleted_at = '') AS purchases,
          (SELECT COUNT(*) FROM expenses WHERE deleted_at = '') AS expenses
        ''').getSingle();
      expect(sourceRows.read<int>('sales'), 0);
      expect(sourceRows.read<int>('purchases'), 0);
      expect(sourceRows.read<int>('expenses'), 0);

      final summary = await const ReportsSnapshotService().summaryFor(
        store,
        now: DateTime.utc(2041, 3, 17, 12),
      );
      final persisted = await database.customSelect('''
        SELECT COUNT(*) AS row_count,
               COALESCE(SUM(sales_total), 0) AS sales_total,
               COALESCE(SUM(sales_count), 0) AS sales_count,
               COALESCE(SUM(purchases_total), 0) AS purchases_total,
               COALESCE(SUM(expenses_total), 0) AS expenses_total
        FROM daily_metrics
        ''').getSingle();

      expect(summary['todaySales'], 0);
      expect(summary['monthSales'], 0);
      expect(summary['monthPurchases'], 0);
      expect(summary['totalExpenses'], 0);
      expect(persisted.read<int>('row_count'), 0);
      expect(persisted.read<double>('sales_total'), 0);
      expect(persisted.read<int>('sales_count'), 0);
      expect(persisted.read<double>('purchases_total'), 0);
      expect(persisted.read<double>('expenses_total'), 0);
    },
  );
}
