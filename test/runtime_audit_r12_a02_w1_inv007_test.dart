import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Assigned case ID: AUD-T01C-R12-A02-W1-INV007-FAILURE-ATOMICITY
  test('failed waste reversal keeps batch, journal, cache, and sync unchanged',
      () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'r12-a02-w1-inv007-product',
        code: 'R12-A02-INV007',
        stock: 0,
        cost: 5,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'R12 INV-007 warehouse',
      code: 'R12-I007',
    );
    await store.inventory.adjustStock(
      productId: 'r12-a02-w1-inv007-product',
      warehouseId: warehouse.id,
      quantityDelta: 6,
      reason: 'R12 INV-007 opening stock',
      operationReferenceId: 'R12-A02-W1-INV007-OPEN',
    );
    await store.inventory.recordWasteLoss(
      productId: 'r12-a02-w1-inv007-product',
      warehouseId: warehouse.id,
      quantity: 2,
      reason: 'R12 INV-007 waste fixture',
      adjustmentCategory: 'damage',
    );
    final original = store.inventory.stockMovements.singleWhere(
      (movement) =>
          movement.productId == 'r12-a02-w1-inv007-product' &&
          movement.type == 'waste',
    );
    final db = SqliteMigrationManager.database!;
    expect(await store.inventory.totalStockFromSqlite(original.productId), 4);
    expect(
      store.inventory.stockMovements
          .where((movement) => movement.reversalOfMovementId == original.id),
      isEmpty,
    );

    final balanceBefore = await db.customSelect(
      'SELECT quantity FROM inventory_batch_balances WHERE batch_id = ? AND warehouse_id = ?',
      variables: <Variable<Object>>[
        Variable<String>(original.batchId),
        Variable<String>(warehouse.id),
      ],
    ).getSingle();
    final journalBefore = await db.customSelect(
      '''
      SELECT status, reversed_entry_id, reversed_by_entry_id
      FROM journal_entries
      WHERE reference_type = 'inventory_waste' AND reference_id = ?
        AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(original.movementGroupId)],
    ).getSingle();
    expect(balanceBefore.read<double>('quantity'), 4);
    expect(journalBefore.read<String>('status'), 'posted');
    expect(journalBefore.read<String>('reversed_entry_id'), '');

    await db.customStatement('''
      CREATE TEMP TRIGGER r12_inv007_abort_reversal_movement
      BEFORE INSERT ON stock_movements
      WHEN NEW.movement_type = 'waste_reversal'
      BEGIN SELECT RAISE(ABORT, 'injected R12 INV-007 reversal movement failure'); END
    ''');
    try {
      await expectLater(
        store.inventory.reverseWasteLossGroup(original.id),
        throwsA(predicate<Object>((error) => error
            .toString()
            .contains('injected R12 INV-007 reversal movement failure'))),
      );
    } finally {
      await db.customStatement(
        'DROP TRIGGER IF EXISTS r12_inv007_abort_reversal_movement',
      );
    }

    final balanceAfter = await db.customSelect(
      'SELECT quantity FROM inventory_batch_balances WHERE batch_id = ? AND warehouse_id = ?',
      variables: <Variable<Object>>[
        Variable<String>(original.batchId),
        Variable<String>(warehouse.id),
      ],
    ).getSingle();
    final journalAfter = await db.customSelect(
      '''
      SELECT status, reversed_entry_id, reversed_by_entry_id
      FROM journal_entries
      WHERE reference_type = 'inventory_waste' AND reference_id = ?
        AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(original.movementGroupId)],
    ).getSingle();
    final reversalCount = await db.customSelect(
      'SELECT COUNT(*) AS n FROM stock_movements WHERE reversal_of_movement_id = ? AND deleted_at = ?',
      variables: <Variable<Object>>[
        Variable<String>(original.id),
        const Variable<String>(''),
      ],
    ).getSingle();
    final reversalSyncCount = await db.customSelect(
      "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'stock_movement' AND operation = 'reverse_waste'",
    ).getSingle();

    expect(balanceAfter.read<double>('quantity'), 4);
    expect(journalAfter.read<String>('status'), 'posted');
    expect(journalAfter.read<String>('reversed_entry_id'), '');
    expect(journalAfter.read<String>('reversed_by_entry_id'), '');
    expect((reversalCount.data['n'] as num).toInt(), 0);
    expect((reversalSyncCount.data['n'] as num).toInt(), 0);
    expect(await store.inventory.totalStockFromSqlite(original.productId), 4);
    expect(
      store.inventory.stockMovements
          .where((movement) => movement.reversalOfMovementId == original.id),
      isEmpty,
    );
    expect(
      store.catalog.stockTrackedProducts
          .singleWhere((product) => product.id == original.productId)
          .stock,
      4,
    );
  });
}
