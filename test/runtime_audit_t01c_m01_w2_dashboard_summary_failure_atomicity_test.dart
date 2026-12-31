import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/dashboard/dashboard_snapshot_service.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-RPT020-FAILURE dashboard cache write failure preserves the prior persisted summary',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-rpt020-dashboard-failure-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-RPT020-FAILURE',
          name: 'M01 W2 dashboard failure product',
          stock: 0,
          price: 13,
          cost: 4,
        ),
      );
      await store.commerce.createSale(
        customerName: 'M01 W2 dashboard failure customer',
        paymentMethod: 'Cash',
        paymentStatus: 'paid',
        items: const <SaleItem>[
          SaleItem(
            productId: productId,
            productName: 'M01 W2 dashboard failure product',
            quantity: 2,
            unitPrice: 13,
          ),
        ],
      );

      const dashboard = DashboardSnapshotService();
      final initialReference = DateTime.now().toLocal();
      final initialState = await dashboard.buildState(
        store,
        now: initialReference,
      );
      expect(initialState.todaySalesTotal, 26);
      final previousRaw =
          LocalDatabaseService.getString('dashboard_snapshot_summary_v2');
      expect(previousRaw, isNotNull);
      final beforeRevision = store.runtime.dashboardRevision;
      final db = SqliteMigrationManager.database!;
      final pendingBefore = (await db.customSelect(
        'SELECT COUNT(*) AS count FROM pending_sync_changes',
      ).getSingle()).read<int>('count');
      await db.customStatement('''
        CREATE TRIGGER m01_w2_reject_dashboard_snapshot
        BEFORE INSERT ON settings
        WHEN NEW.key = 'dashboard_snapshot_summary_v2'
        BEGIN SELECT RAISE(ABORT, 'M01 W2 injected dashboard cache failure'); END
      ''');

      await expectLater(
        dashboard.buildState(
          store,
          now: initialReference.add(const Duration(days: 1)),
        ),
        throwsA(anything),
      );

      expect(
        LocalDatabaseService.getString('dashboard_snapshot_summary_v2'),
        previousRaw,
      );
      final restored = await dashboard.loadCachedSummary(
        storeId: store.runtime.identity.storeId,
      );
      expect(restored, isNotNull);
      expect(restored!.summary['todaySalesTotal'], 26);
      expect(restored.referenceUtc.toLocal().day, initialReference.day);
      expect(store.runtime.dashboardRevision, beforeRevision);
      final pendingAfter = (await db.customSelect(
        'SELECT COUNT(*) AS count FROM pending_sync_changes',
      ).getSingle()).read<int>('count');
      expect(pendingAfter, pendingBefore);
      final persistedCache = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'dashboard_snapshot_summary_v2'",
      ).getSingle();
      expect(persistedCache.read<String>('value'), previousRaw);
    },
  );
}
