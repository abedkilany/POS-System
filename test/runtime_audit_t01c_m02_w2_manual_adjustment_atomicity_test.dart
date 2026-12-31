import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02 manual adjustment journal failure leaves no partial stock effects', () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm02-w2-adjustment-atomic-product';
    const operationId = 'm02-w2-adjust-atomic-op';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId,
      code: 'M02-W2-ATOMIC',
      name: 'Atomic adjustment item',
      stock: 0,
      cost: 5,
    ));
    final warehouse = await store.inventory.createWarehouse(name: 'Atomic adjustment stock');
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TEMP TRIGGER m02_w2_abort_adjustment_journal
      BEFORE INSERT ON journal_entries
      WHEN NEW.reference_id = '$operationId'
      BEGIN SELECT RAISE(ABORT, 'M02-W2 injected adjustment journal failure'); END
    ''');
    try {
      await expectLater(
        store.inventory.adjustStock(
          productId: productId,
          warehouseId: warehouse.id,
          quantityDelta: 2,
          reason: 'Atomicity probe',
          operationReferenceId: operationId,
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('M02-W2 injected adjustment journal failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER m02_w2_abort_adjustment_journal');
    }

    final movements = await db.customSelect(
      'SELECT id FROM stock_movements WHERE movement_group_id = ?',
      variables: const [Variable<String>(operationId)],
    ).get();
    final journals = await db.customSelect(
      'SELECT id FROM journal_entries WHERE reference_id = ?',
      variables: const [Variable<String>(operationId)],
    ).get();
    final batches = await db.customSelect(
      'SELECT id FROM inventory_batches WHERE source_id = ?',
      variables: const [Variable<String>(operationId)],
    ).get();
    expect(movements, isEmpty);
    expect(journals, isEmpty);
    expect(batches, isEmpty);
    expect(store.inventory.products.singleWhere((item) => item.id == productId).stock, 0);
    expect(store.sync.changes.where((item) => item.entityId.startsWith(operationId)), isEmpty);
  });
}
