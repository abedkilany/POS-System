import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-INV-007-ATOMICITY injected journal failure rolls back waste reversal',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w2-waste-failure-product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W2-WASTE-FAIL',
          name: 'Waste rollback item',
          stock: 0,
          cost: 5,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'Waste rollback warehouse',
        code: 'M02-W2-WST-FAIL',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 7,
        reason: 'opening stock for reversal failure',
        adjustmentCategory: 'opening',
        operationReferenceId: 'm02-w2-waste-opening',
      );
      await store.inventory.recordWasteLoss(
        productId: productId,
        warehouseId: warehouse.id,
        quantity: 2,
        reason: 'candidate rollback waste',
        adjustmentCategory: 'expired',
      );
      final original = store.inventory.stockMovements.singleWhere(
        (movement) =>
            movement.productId == productId && movement.type == 'waste',
      );
      final groupId = original.movementGroupId.isEmpty
          ? original.id
          : original.movementGroupId;
      final db = SqliteMigrationManager.database!;

      await db.customStatement('''
        CREATE TRIGGER m02_w2_abort_waste_reversal_journal
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'inventory_waste_reversal'
          AND NEW.reference_id = '$groupId'
        BEGIN
          SELECT RAISE(ABORT, 'injected waste reversal journal failure');
        END
      ''');
      await expectLater(
        store.inventory.reverseWasteLossGroup(original.id),
        throwsA(anything),
      );
      await db.customStatement(
        'DROP TRIGGER m02_w2_abort_waste_reversal_journal',
      );

      expect(await store.inventory.totalStockFromSqlite(productId), 5);
      final reversalMovements = await db.customSelect(
        '''SELECT COUNT(*) AS n FROM stock_movements
           WHERE reversal_of_movement_id = ? AND deleted_at = '' ''',
        variables: <Variable<Object>>[Variable<String>(original.id)],
      ).getSingle();
      expect(reversalMovements.read<int>('n'), 0);
      final originalJournal = await db.customSelect(
        '''SELECT COUNT(*) AS n FROM journal_entries je
           WHERE je.reference_type = 'inventory_waste'
             AND je.reference_id = ? AND je.status = 'posted'
             AND je.deleted_at = ''
             AND NOT EXISTS (
               SELECT 1 FROM journal_entries rev
               WHERE rev.reversed_entry_id = je.id
                 AND rev.status = 'posted' AND rev.deleted_at = ''
             )''',
        variables: <Variable<Object>>[Variable<String>(groupId)],
      ).getSingle();
      expect(originalJournal.read<int>('n'), 1);
      final reversalJournal = await db.customSelect(
        '''SELECT COUNT(*) AS n FROM journal_entries
           WHERE reference_type = 'inventory_waste_reversal'
             AND reference_id = ? AND deleted_at = '' ''',
        variables: <Variable<Object>>[Variable<String>(groupId)],
      ).getSingle();
      expect(reversalJournal.read<int>('n'), 0);
      final reversalSyncEvents = await db.customSelect(
        '''SELECT COUNT(*) AS n FROM sync_events
           WHERE entity_type = 'stock_movement'
             AND entity_id = ? AND operation = 'reverse_waste' ''',
        variables: <Variable<Object>>[
          Variable<String>('reversal_${original.id}'),
        ],
      ).getSingle();
      expect(reversalSyncEvents.read<int>('n'), 0);
    },
  );
}
