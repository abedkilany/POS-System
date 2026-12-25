import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-INV-005-ATOMICITY injected repost failure rolls back edit',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w2-adjust-failure-product';
      const operationId = 'm02-w2-adjust-failure-operation';
      const nextJournalReference =
          '$operationId:inventory_adjustment_edit:v2';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W2-ADJ-FAIL',
          name: 'Adjustment rollback item',
          stock: 0,
          cost: 4,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'Adjustment rollback warehouse',
        code: 'M02-W2-ADJ-FAIL',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'initial adjustment',
        adjustmentCategory: 'opening',
        operationReferenceId: operationId,
      );
      final initialVersion =
          await store.inventory.manualStockAdjustmentVersion(operationId);
      expect(initialVersion, 1);
      final db = SqliteMigrationManager.database!;

      await db.customStatement('''
        CREATE TRIGGER m02_w2_abort_adjustment_edit_repost
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'inventory_adjustment'
          AND NEW.reference_id = '$nextJournalReference'
        BEGIN
          SELECT RAISE(ABORT, 'injected adjustment repost failure');
        END
      ''');
      await expectLater(
        store.inventory.editStockAdjustment(
          operationReferenceId: operationId,
          expectedVersion: initialVersion,
          quantityDelta: 2,
          reason: 'replacement adjustment',
          adjustmentCategory: 'opening',
        ),
        throwsA(anything),
      );
      await db.customStatement(
        'DROP TRIGGER m02_w2_abort_adjustment_edit_repost',
      );

      expect(await store.inventory.totalStockFromSqlite(productId), 5);
      expect(
        await store.inventory.manualStockAdjustmentVersion(operationId),
        initialVersion,
      );
      final movementCount = await db.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements '
        'WHERE movement_group_id = ? AND deleted_at = \'\'',
        variables: const <Variable<Object>>[Variable<String>(operationId)],
      ).getSingle();
      expect(movementCount.read<int>('n'), 1);
      final reversalCount = await db.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements '
        'WHERE movement_group_id = ? AND reversal_of_movement_id != \'\' '
        'AND deleted_at = \'\'',
        variables: const <Variable<Object>>[Variable<String>(operationId)],
      ).getSingle();
      expect(reversalCount.read<int>('n'), 0);
      final activeOriginalJournal = await db.customSelect(
        '''SELECT COUNT(*) AS n FROM journal_entries je
           WHERE je.reference_type = 'inventory_adjustment'
             AND je.reference_id = ? AND je.status = 'posted'
             AND je.deleted_at = ''
             AND NOT EXISTS (
               SELECT 1 FROM journal_entries rev
               WHERE rev.reversed_entry_id = je.id
                 AND rev.status = 'posted' AND rev.deleted_at = ''
             )''',
        variables: const <Variable<Object>>[Variable<String>(operationId)],
      ).getSingle();
      expect(activeOriginalJournal.read<int>('n'), 1);
      final replacementJournalCount = await db.customSelect(
        '''SELECT COUNT(*) AS n FROM journal_entries
           WHERE reference_type = 'inventory_adjustment'
             AND reference_id = ? AND deleted_at = '' ''',
        variables: const <Variable<Object>>[
          Variable<String>(nextJournalReference),
        ],
      ).getSingle();
      expect(replacementJournalCount.read<int>('n'), 0);
      final replacementMovementEvents = await db.customSelect(
        '''SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'stock_movement'
             AND operation = 'edit_adjustment'
             AND entity_id LIKE ?''',
        variables: const <Variable<Object>>[
          Variable<String>('$operationId-inventory-adjustment-edit-v2%'),
        ],
      ).getSingle();
      expect(replacementMovementEvents.read<int>('n'), 0);
    },
  );
}
