import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('posted adjustment edit replaces stock effect and preserves reversal',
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
