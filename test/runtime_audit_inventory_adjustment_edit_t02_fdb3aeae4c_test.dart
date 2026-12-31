// T02 targeted integration: efbcb9080904fc31a0f331c1e01ae69c464a44a7
// Original witness: test/runtime_audit_inventory_adjustment_edit_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-M02-W2-INV-005-X-01 adjustment edit updates batches and accounting',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'audit-adjust-edit-product';
    const operationId = 'audit-adjust-edit-operation';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'AUD-ADJ-EDIT',
        name: 'Adjustment item',
        stock: 0,
        cost: 4,
      ),
    );
    final warehouse = await store.inventory.createWarehouse(
      name: 'Adjustment edit warehouse',
      code: 'AUD-ADJ-EDIT',
    );
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 5,
      reason: 'initial count correction',
      adjustmentCategory: 'opening',
      operationReferenceId: operationId,
    );
    expect(await store.inventory.totalStockFromSqlite(productId), 5);
    final initialVersion =
        await store.inventory.manualStockAdjustmentVersion(operationId);
    expect(initialVersion, 1);
    await expectLater(
      store.inventory.editStockAdjustment(
        operationReferenceId: operationId,
        expectedVersion: initialVersion,
        quantityDelta: 0,
        reason: 'zero edit must be rejected',
      ),
      throwsArgumentError,
    );
    expect(await store.inventory.totalStockFromSqlite(productId), 5);
    expect(
      await store.inventory.manualStockAdjustmentVersion(operationId),
      initialVersion,
    );

    await store.inventory.editStockAdjustment(
      operationReferenceId: operationId,
      expectedVersion: initialVersion,
      quantityDelta: 2,
      reason: 'corrected opening count',
      adjustmentCategory: 'opening',
      evidenceRef: 'count-sheet-17',
    );

    expect(await store.inventory.totalStockFromSqlite(productId), 2);
    final batchBalance = await SqliteMigrationManager.database!.customSelect(
      '''
      SELECT COALESCE(SUM(quantity), 0) AS quantity
      FROM inventory_batch_balances
      WHERE store_id = ? AND warehouse_id = ? AND product_id = ?
      ''',
      variables: <Variable<Object>>[
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(warehouse.id),
        const Variable<String>(productId),
      ],
    ).getSingle();
    expect(batchBalance.read<double>('quantity'), 2);
    expect(
      await store.inventory.manualStockAdjustmentVersion(operationId),
      2,
    );
    final db = SqliteMigrationManager.database!;
    final movementRows = await db.customSelect(
      '''
      SELECT id, movement_type, quantity, reversal_of_movement_id
      FROM stock_movements
      WHERE product_id = ? AND deleted_at = ''
      ORDER BY created_at, id
      ''',
      variables: const <Variable<Object>>[Variable<String>(productId)],
    ).get();
    expect(movementRows, hasLength(3));
    final original = movementRows.singleWhere(
      (row) => row.read<String>('id') == operationId,
    );
    final reversal = movementRows.singleWhere(
      (row) => row.read<String>('reversal_of_movement_id').isNotEmpty,
    );
    final replacement = movementRows.singleWhere(
      (row) =>
          row.read<double>('quantity') == 2 &&
          row.read<String>('movement_type') == 'inventory_adjustment',
    );
    expect(original.read<String>('movement_type'), 'inventory_adjustment');
    expect(original.read<double>('quantity'), 5);
    expect(reversal.read<String>('movement_type'), 'inventory_adjustment_reversal');
    expect(reversal.read<double>('quantity'), -5);
    expect(
      reversal.read<String>('reversal_of_movement_id'),
      original.read<String>('id'),
    );
    expect(replacement.read<String>('movement_type'), 'inventory_adjustment');
    expect(replacement.read<double>('quantity'), 2);

    // The inventory edit also crosses into the accounting ledger: the first
    // posted adjustment must be reversed and the v2 replacement must carry
    // the value of the edited two-unit adjustment.
    final originalJournal = await db.customSelect(
      '''SELECT id FROM journal_entries
         WHERE reference_type = 'inventory_adjustment'
           AND reference_id = ? AND deleted_at = ''
         ORDER BY created_at, id LIMIT 1''',
      variables: const <Variable<Object>>[Variable<String>(operationId)],
    ).getSingle();
    final originalJournalId = originalJournal.read<String>('id');
    final reversalJournal = await db.customSelect(
      '''SELECT id FROM journal_entries
         WHERE reference_type = 'inventory_adjustment_reversal'
           AND reversed_entry_id = ? AND status = 'posted' AND deleted_at = ''
         LIMIT 1''',
      variables: <Variable<Object>>[Variable<String>(originalJournalId)],
    ).getSingle();
    final replacementJournal = await db.customSelect(
      '''SELECT id FROM journal_entries
         WHERE reference_type = 'inventory_adjustment'
           AND reference_id = ? AND status = 'posted' AND deleted_at = ''
         LIMIT 1''',
      variables: const <Variable<Object>>[
        Variable<String>('$operationId:inventory_adjustment_edit:v2'),
      ],
    ).getSingle();
    Future<void> expectBalancedJournalValue(String entryId, double value) async {
      final rows = await db.customSelect(
        '''SELECT debit, credit FROM journal_lines
           WHERE entry_id = ? ORDER BY line_no''',
        variables: <Variable<Object>>[Variable<String>(entryId)],
      ).get();
      expect(rows, hasLength(2));
      final debit = rows.fold<double>(
        0,
        (sum, row) => sum + row.read<double>('debit'),
      );
      final credit = rows.fold<double>(
        0,
        (sum, row) => sum + row.read<double>('credit'),
      );
      expect(debit, value);
      expect(credit, value);
    }

    await expectBalancedJournalValue(
      reversalJournal.read<String>('id'),
      20,
    );
    await expectBalancedJournalValue(
      replacementJournal.read<String>('id'),
      8,
    );

    await expectLater(
      store.inventory.editStockAdjustment(
        operationReferenceId: operationId,
        expectedVersion: initialVersion,
        quantityDelta: 8,
        reason: 'stale edit must not apply',
      ),
      throwsStateError,
    );
    expect(await store.inventory.totalStockFromSqlite(productId), 2);
    expect(
      await store.inventory.manualStockAdjustmentVersion(operationId),
      2,
    );
  });
}
