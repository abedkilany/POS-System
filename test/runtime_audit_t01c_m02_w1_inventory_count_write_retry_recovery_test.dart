import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

// Evidence status: NOT_RUN. The failed first count write splits cache and
// SQLite; retrying the public operation then persists the same correction.
void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-013-FA-02 retry after count line write failure persists the cached correction',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w1-count-line-retry-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(id: productId, code: 'M02-COUNT-RETRY'),
      );
      final session = await store.inventory.createInventoryCountSession(
        notes: 'count line retry recovery fixture',
      );
      final database = SqliteMigrationManager.database!;
      const trigger = 'audit_m02_w1_reject_count_line_retry_write';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON inventory_counts
        WHEN NEW.id = '${session.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected count line first write failure');
        END;
      ''');
      const updateTrigger = 'audit_m02_w1_reject_count_line_retry_update';
      await database.customStatement('''
        CREATE TRIGGER $updateTrigger
        BEFORE UPDATE ON inventory_counts
        WHEN NEW.id = '${session.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected count line first write failure');
        END;
      ''');

      try {
        await expectLater(
          store.inventory.countInventoryLine(
            sessionId: session.id,
            productId: productId,
            countedQty: 6,
            note: 'retry after first write fails',
          ),
          throwsA(anything),
        );
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
        await database.customStatement(
          'DROP TRIGGER IF EXISTS $updateTrigger',
        );
      }

      final liveAfterFailure = store.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id);
      final durableAfterFailure =
          (await BusinessSqliteStore.readInventoryCounts(database))
              .singleWhere((item) => item.id == session.id);
      expect(
        liveAfterFailure.lines.singleWhere((line) => line.productId == productId)
            .countedQty,
        6,
      );
      expect(
        durableAfterFailure.lines
            .singleWhere((line) => line.productId == productId)
            .isCounted,
        isFalse,
      );

      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: productId,
        countedQty: 6,
        note: 'retry after first write fails',
      );

      final liveAfterRetry = store.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id);
      final durableAfterRetry =
          (await BusinessSqliteStore.readInventoryCounts(database))
              .singleWhere((item) => item.id == session.id);
      final liveLine =
          liveAfterRetry.lines.singleWhere((line) => line.productId == productId);
      final durableLine = durableAfterRetry.lines
          .singleWhere((line) => line.productId == productId);
      expect(liveLine.isCounted, isTrue);
      expect(liveLine.countedQty, 6);
      expect(liveLine.note, 'retry after first write fails');
      expect(durableLine.isCounted, isTrue);
      expect(durableLine.countedQty, 6);
      expect(durableLine.note, liveLine.note);
      final rawDurableLine = await database.customSelect(
        '''SELECT counted_qty, note FROM inventory_count_lines
           WHERE inventory_count_id = ? AND product_id = ?''',
        variables: <Variable<Object>>[
          Variable<String>(session.id),
          const Variable<String>(productId),
        ],
      ).getSingle();
      expect(rawDurableLine.read<double>('counted_qty'), 6);
      expect(rawDurableLine.read<String>('note'), 'retry after first write fails');
    },
  );
}
