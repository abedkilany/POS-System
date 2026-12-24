import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W3 blocking an existing expiry batch persists the status envelope', () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm02-w3-expiry-normal-product';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId,
      code: 'M02-W3-EXPIRY-NORMAL',
      name: 'M02 W3 expiry normal product',
      stock: 0,
      cost: 2,
    ));
    final warehouse = await store.inventory.createWarehouse(name: 'M02 W3 normal expiry warehouse');
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 3,
      reason: 'Create a real batch for status update',
      adjustmentCategory: 'opening',
      operationReferenceId: 'm02-w3-expiry-normal-seed',
    );
    final db = SqliteMigrationManager.database!;
    final batch = await db.customSelect(
      'SELECT id, status, version FROM inventory_batches WHERE product_id = ?',
      variables: [Variable<String>(productId)],
    ).getSingle();
    final batchId = batch.read<String>('id');
    expect(batch.read<String>('status'), 'active');
    final startingVersion = batch.read<int>('version');

    await store.inventory.setExpiryBatchStatus(batchId, 'blocked');

    final persisted = await db.customSelect(
      'SELECT status, version FROM inventory_batches WHERE id = ?',
      variables: [Variable<String>(batchId)],
    ).getSingle();
    expect(persisted.read<String>('status'), 'blocked');
    expect(persisted.read<int>('version'), startingVersion + 1);
    final event = store.sync.changes.singleWhere((change) =>
        change.entityType == 'inventory_batch' &&
        change.entityId == batchId &&
        change.operation == 'status');
    expect(event.payload['id'], batchId);
    expect(event.payload['status'], 'blocked');
  });
}
