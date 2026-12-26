import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-INV-013-FA-01 count-line commit failure compares cache, durable rows, events, and stock',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-count-line-failure-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W3-COUNT-FAILURE',
          name: 'M02 W3 Count Failure Product',
          stock: 0,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M02 W3 count failure warehouse',
        code: 'M02-W3-CFW',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 4,
        reason: 'M02 count-line failure stock preimage',
        operationReferenceId: 'AUD-T01C-M02-W3-INV013-SEED',
      );
      final session = await store.inventory.createInventoryCountSession(
        warehouseId: warehouse.id,
        notes: 'count line failure fixture',
      );
      final db = SqliteMigrationManager.database!;
      final sessionBefore = await db.customSelect(
        'SELECT id, count_no, warehouse_id, status, notes, version, '
        'created_at, updated_at FROM inventory_counts WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(session.id)],
      ).getSingle();
      final lineBefore = await db.customSelect(
        'SELECT id, snapshot_stock, counted_qty, counted_at, counted_by, note '
        'FROM inventory_count_lines WHERE inventory_count_id = ? AND product_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(session.id),
          const Variable<String>(productId),
        ],
      ).getSingle();
      expect(lineBefore.read<double>('snapshot_stock'), 4);
      final eventCountBefore = await db.customSelect(
        'SELECT COUNT(*) AS n FROM sync_events WHERE entity_id = ?',
        variables: <Variable<Object>>[Variable<String>(session.id)],
      ).getSingle();
      final movementCountBefore = await db.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements WHERE product_id = ?',
        variables: const <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      final warehouseBefore = await db.customSelect(
        'SELECT quantity FROM warehouse_inventory '
        'WHERE product_id = ? AND warehouse_id = ?',
        variables: <Variable<Object>>[
          const Variable<String>(productId),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();

      await db.customStatement('''
        CREATE TRIGGER w3_reject_count_line_insert
        BEFORE INSERT ON inventory_counts
        WHEN NEW.id = '${session.id}'
        BEGIN SELECT RAISE(ABORT, 'W3 injected count-line commit failure'); END
      ''');
      await db.customStatement('''
        CREATE TRIGGER w3_reject_count_line_update
        BEFORE UPDATE ON inventory_counts
        WHEN NEW.id = '${session.id}'
        BEGIN SELECT RAISE(ABORT, 'W3 injected count-line commit failure'); END
      ''');
      try {
        await expectLater(
          store.inventory.countInventoryLine(
            sessionId: session.id,
            productId: productId,
            countedQty: 3,
            note: 'failed durable count write',
          ),
          throwsA(
            predicate<Object>(
              (error) => error.toString().contains(
                'W3 injected count-line commit failure',
              ),
            ),
          ),
        );
      } finally {
        await db.customStatement('DROP TRIGGER IF EXISTS w3_reject_count_line_insert');
        await db.customStatement('DROP TRIGGER IF EXISTS w3_reject_count_line_update');
      }

      final liveSession = store.inventory.inventoryCountSessions
          .singleWhere((item) => item.id == session.id);
      final liveLine =
          liveSession.lines.singleWhere((item) => item.productId == productId);
      expect(liveSession.status, 'open');
      expect(liveLine.isCounted, isTrue);
      expect(liveLine.countedQty, 3);
      expect(liveLine.note, 'failed durable count write');
      expect(liveSession.updatedAt, isNot(session.updatedAt));

      final sessionAfter = await db.customSelect(
        'SELECT id, count_no, warehouse_id, status, notes, version, '
        'created_at, updated_at FROM inventory_counts WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(session.id)],
      ).getSingle();
      expect(sessionAfter.data, sessionBefore.data);
      final lineAfter = await db.customSelect(
        'SELECT id, snapshot_stock, counted_qty, counted_at, counted_by, note '
        'FROM inventory_count_lines WHERE inventory_count_id = ? AND product_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(session.id),
          const Variable<String>(productId),
        ],
      ).getSingle();
      expect(lineAfter.data, lineBefore.data);
      expect(lineAfter.read<double>('counted_qty'), 0);
      expect(lineAfter.read<String>('note'), isEmpty);

      final eventCountAfter = await db.customSelect(
        'SELECT COUNT(*) AS n FROM sync_events WHERE entity_id = ?',
        variables: <Variable<Object>>[Variable<String>(session.id)],
      ).getSingle();
      expect(eventCountAfter.read<int>('n'), eventCountBefore.read<int>('n'));
      final movementCountAfter = await db.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements WHERE product_id = ?',
        variables: const <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(movementCountAfter.read<int>('n'), movementCountBefore.read<int>('n'));
      final warehouseAfter = await db.customSelect(
        'SELECT quantity FROM warehouse_inventory '
        'WHERE product_id = ? AND warehouse_id = ?',
        variables: <Variable<Object>>[
          const Variable<String>(productId),
          Variable<String>(warehouse.id),
        ],
      ).getSingle();
      expect(warehouseAfter.read<double>('quantity'), warehouseBefore.read<double>('quantity'));
    },
  );
}
