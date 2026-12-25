import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-INV-013-FA-01 count line write failure compares live and durable state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w1-count-line-failure-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(id: productId, code: 'M02-COUNT-FAILURE'),
      );
      final session = await store.inventory.createInventoryCountSession(
        notes: 'count line failure fixture',
      );
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w1_reject_inventory_count_line_insert
        BEFORE INSERT ON inventory_counts
        WHEN NEW.id = '${session.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 count line failure');
        END
      ''');
      await database.customStatement('''
        CREATE TRIGGER w1_reject_inventory_count_line_update
        BEFORE UPDATE ON inventory_counts
        WHEN NEW.id = '${session.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 count line failure');
        END
      ''');
      addTearDown(() async {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w1_reject_inventory_count_line_insert',
        );
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w1_reject_inventory_count_line_update',
        );
      });

      await expectLater(
        store.inventory.countInventoryLine(
          sessionId: session.id,
          productId: productId,
          countedQty: 3,
          note: 'failed durable count write',
        ),
        throwsA(isNotNull),
      );
      await database.customStatement(
        'DROP TRIGGER IF EXISTS w1_reject_inventory_count_line_insert',
      );
      await database.customStatement(
        'DROP TRIGGER IF EXISTS w1_reject_inventory_count_line_update',
      );

      final liveSession = store.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id);
      final liveLine =
          liveSession.lines.singleWhere((line) => line.productId == productId);
      expect(liveLine.isCounted, isTrue);
      expect(liveLine.countedQty, 3);
      expect(liveLine.note, 'failed durable count write');

      final durableSession = (await BusinessSqliteStore.readInventoryCounts(
        database,
      )).singleWhere((item) => item.id == session.id);
      final durableLine = durableSession.lines
          .singleWhere((line) => line.productId == productId);
      expect(durableLine.isCounted, isFalse);
      expect(durableLine.countedQty, 0);
      final rawDurableLine = await database.customSelect(
        '''SELECT counted_qty, note FROM inventory_count_lines
           WHERE inventory_count_id = ? AND product_id = ?''',
        variables: <Variable<Object>>[
          Variable<String>(session.id),
          const Variable<String>(productId),
        ],
      ).getSingle();
      expect(rawDurableLine.read<double>('counted_qty'), 0);
      expect(rawDurableLine.read<String>('note'), isEmpty);
    },
  );
}
