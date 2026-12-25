import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-012-FA-01 failed count-session write leaves cached counted quantity ahead of SQLite',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'audit-count-line-failure',
        code: 'AUD-COUNT-LINE-FAILURE',
        stock: 0,
        price: 12,
        cost: 7,
      ));
      final session = await store.inventory.createInventoryCountSession();
      final database = SqliteMigrationManager.database!;
      final durableBefore =
          (await BusinessSqliteStore.readInventoryCounts(database))
              .singleWhere((row) => row.id == session.id);
      expect(
        durableBefore.lines
            .singleWhere((line) => line.productId == 'audit-count-line-failure')
            .isCounted,
        isFalse,
      );

      const trigger = 'audit_m02_w1_reject_count_session_update';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON inventory_counts
        WHEN NEW.id = '${session.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected inventory count persistence failure');
        END;
      ''');

      try {
        await expectLater(
          store.inventory.countInventoryLine(
            sessionId: session.id,
            productId: 'audit-count-line-failure',
            countedQty: 4,
            note: 'attempted count',
          ),
          throwsA(anything),
        );

        final cachedAfter = store.inventory.inventoryCountSessions
            .singleWhere((row) => row.id == session.id);
        final durableAfter =
            (await BusinessSqliteStore.readInventoryCounts(database))
                .singleWhere((row) => row.id == session.id);
        final cachedLine = cachedAfter.lines
            .singleWhere((line) => line.productId == 'audit-count-line-failure');
        final durableLine = durableAfter.lines
            .singleWhere((line) => line.productId == 'audit-count-line-failure');
        expect(cachedLine.isCounted, isTrue);
        expect(cachedLine.countedQty, 4);
        expect(cachedLine.note, 'attempted count');
        expect(durableLine.isCounted, isFalse);
        expect(durableLine.countedQty, isNull);
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
