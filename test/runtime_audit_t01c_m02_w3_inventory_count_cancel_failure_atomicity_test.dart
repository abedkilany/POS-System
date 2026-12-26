import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

// Evidence status: NOT_RUN. This probes the durable and AppStore postimages
// after a failure at the cancellation row write.
void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-017-FA-01 cancellation write failure exposes memory and SQLite split',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final session = await store.inventory.createInventoryCountSession(
        notes: 'open count for injected cancel failure',
      );
      final database = SqliteMigrationManager.database!;
      final durableBefore = (await BusinessSqliteStore.readInventoryCounts(
        database,
      )).singleWhere((item) => item.id == session.id);
      expect(durableBefore.status, 'open');

      await database.customStatement('''
        CREATE TRIGGER w3_reject_inventory_count_cancel
        BEFORE UPDATE ON inventory_counts
        WHEN OLD.id = '${session.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected W3 inventory count cancel failure');
        END
      ''');
      try {
        await expectLater(
          store.inventory.cancelInventoryCount(session.id),
          throwsA(
            predicate<Object>(
              (error) =>
                  error.toString().contains(
                    'injected W3 inventory count cancel failure',
                  ),
            ),
          ),
        );

        final visibleAfterFailure = store.inventory.inventoryCountSessions
            .singleWhere((item) => item.id == session.id);
        expect(visibleAfterFailure.status, 'cancelled');

        final durableAfterFailure = (await BusinessSqliteStore.readInventoryCounts(
          database,
        )).singleWhere((item) => item.id == session.id);
        expect(durableAfterFailure.status, 'open');
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w3_reject_inventory_count_cancel',
        );
      }
    },
  );
}
