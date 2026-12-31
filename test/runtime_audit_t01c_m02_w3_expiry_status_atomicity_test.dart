import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W3 failed expiry status write leaves the real batch unchanged', () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm02-w3-expiry-atomicity-product';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId,
      code: 'M02-W3-EXPIRY-ATOMIC',
      name: 'M02 W3 expiry atomicity product',
      stock: 0,
      cost: 2,
    ));
    final warehouse = await store.inventory.createWarehouse(name: 'M02 W3 atomic expiry warehouse');
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 3,
      reason: 'Create a real batch for injected status-write failure',
      adjustmentCategory: 'opening',
      operationReferenceId: 'm02-w3-expiry-atomic-seed',
    );
    final db = SqliteMigrationManager.database!;
    final batch = await db.customSelect(
      'SELECT id, status, version FROM inventory_batches WHERE product_id = ?',
      variables: [Variable<String>(productId)],
    ).getSingle();
    final batchId = batch.read<String>('id');
    final originalStatus = batch.read<String>('status');
    final originalVersion = batch.read<int>('version');
    final beforeEvents = store.sync.changes.where((event) =>
        event.entityType == 'inventory_batch' &&
        event.entityId == batchId &&
        event.operation == 'status').length;
    await db.customStatement('''
      CREATE TEMP TRIGGER m02_w3_abort_expiry_status
      BEFORE UPDATE OF status ON inventory_batches
      WHEN OLD.id = '$batchId'
      BEGIN SELECT RAISE(ABORT, 'm02 w3 injected expiry status failure'); END
    ''');
    try {
      await expectLater(
        store.inventory.setExpiryBatchStatus(batchId, 'blocked'),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('m02 w3 injected expiry status failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER m02_w3_abort_expiry_status');
    }

    final persisted = await db.customSelect(
      'SELECT status, version FROM inventory_batches WHERE id = ?',
      variables: [Variable<String>(batchId)],
    ).getSingle();
    expect(persisted.read<String>('status'), originalStatus);
    expect(persisted.read<int>('version'), originalVersion);
    expect(
      store.sync.changes.where((event) =>
          event.entityType == 'inventory_batch' &&
          event.entityId == batchId &&
          event.operation == 'status').length,
      beforeEvents,
    );
  });
}
