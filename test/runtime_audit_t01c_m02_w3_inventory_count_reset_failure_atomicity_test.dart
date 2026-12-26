import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

// Evidence status: NOT_RUN. The injected failure is limited to the count-row
// write and compares the AppStore projection with the durable SQLite row.
void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-014-FA-01 reset write failure exposes memory and SQLite split',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm02-w3-reset-failure-product',
          code: 'M02-W3-RF',
          stock: 0,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 reset failure warehouse',
        code: 'M02-W3-RF',
      );
      final session = await store.inventory.createInventoryCountSession(
        warehouseId: warehouse.id,
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: 'm02-w3-reset-failure-product',
        countedQty: 5,
        note: 'count before injected reset persistence failure',
      );

      final database = SqliteMigrationManager.database!;
      final durableBefore = (await BusinessSqliteStore.readInventoryCounts(
        database,
      )).singleWhere((item) => item.id == session.id);
      expect(durableBefore.lines.single.countedQty, 5);

      await database.customStatement('''
        CREATE TRIGGER w3_reject_inventory_count_reset
        BEFORE UPDATE ON inventory_counts
        WHEN OLD.id = '${session.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 inventory count reset failure');
        END
      ''');
      try {
        await expectLater(
          store.inventory.resetInventoryCountLine(
            sessionId: session.id,
            productId: 'm02-w3-reset-failure-product',
          ),
          throwsA(
            predicate<Object>(
              (error) =>
                  error.toString().contains(
                    'injected W3 inventory count reset failure',
                  ),
            ),
          ),
        );

        final visibleAfterFailure = store.inventory.inventoryCountSessions
            .singleWhere((item) => item.id == session.id);
        expect(visibleAfterFailure.lines.single.isCounted, isFalse);
        expect(visibleAfterFailure.lines.single.countedQty, isNull);

        final durableAfterFailure = (await BusinessSqliteStore.readInventoryCounts(
          database,
        )).singleWhere((item) => item.id == session.id);
        expect(durableAfterFailure.lines.single.isCounted, isTrue);
        expect(durableAfterFailure.lines.single.countedQty, 5);
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w3_reject_inventory_count_reset',
        );
      }
    },
  );
}
