import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/localized_domain_exception.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W3 unsupported expiry batch status is rejected before dispatch', () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm02-w3-expiry-status-product';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId,
      code: 'M02-W3-EXPIRY',
      name: 'M02 W3 expiry status product',
      stock: 0,
      cost: 2,
    ));
    final warehouse = await store.inventory.createWarehouse(name: 'M02 W3 expiry warehouse');
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 3,
      reason: 'Create a real batch for status validation',
      adjustmentCategory: 'opening',
      operationReferenceId: 'm02-w3-expiry-seed',
    );
    final db = SqliteMigrationManager.database!;
    final batch = await db.customSelect(
      'SELECT id, status, version FROM inventory_batches WHERE product_id = ?',
      variables: [Variable<String>(productId)],
    ).getSingle();
    final batchId = batch.read<String>('id');
    expect(batch.read<String>('status'), 'active');
    final startingVersion = batch.read<int>('version');
    final before = store.sync.changes.where((event) =>
        event.entityType == 'inventory_batch' && event.operation == 'status').length;

    await expectLater(
      store.inventory.setExpiryBatchStatus(batchId, 'recalled'),
      throwsA(isA<LocalizedDomainException>().having(
        (error) => error.fallback,
        'fallback',
        'Unsupported batch status.',
      )),
    );

    final persisted = await db.customSelect(
      'SELECT status, version FROM inventory_batches WHERE id = ?',
      variables: [Variable<String>(batchId)],
    ).getSingle();
    expect(persisted.read<String>('status'), 'active');
    expect(persisted.read<int>('version'), startingVersion);

    expect(
      store.sync.changes.where((event) =>
          event.entityType == 'inventory_batch' && event.operation == 'status').length,
      before,
    );
  });
}
