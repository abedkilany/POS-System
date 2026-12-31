import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W3 blocked expiry batch status survives a fresh store reopen', () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm02-w3-expiry-restart-product';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId,
      code: 'M02-W3-EXPIRY-RESTART',
      name: 'M02 W3 expiry restart product',
      stock: 0,
      cost: 2,
    ));
    final warehouse = await store.inventory.createWarehouse(name: 'M02 W3 restart expiry warehouse');
    await store.inventory.adjustStock(
      productId: productId,
      warehouseId: warehouse.id,
      quantityDelta: 3,
      reason: 'Create a real batch for restart validation',
      adjustmentCategory: 'opening',
      operationReferenceId: 'm02-w3-expiry-restart-seed',
    );
    final db = SqliteMigrationManager.database!;
    final batch = await db.customSelect(
      'SELECT id FROM inventory_batches WHERE product_id = ?',
      variables: [Variable<String>(productId)],
    ).getSingle();
    final batchId = batch.read<String>('id');
    await store.inventory.setExpiryBatchStatus(batchId, 'blocked');

    await support.shutdownPhase5SqliteStoreForTesting();
    final status = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    expect(status.sqliteFoundationReady, isTrue);
    await LocalDatabaseService.useSqliteDatabaseForTesting(SqliteMigrationManager.database!);
    await LocalDatabaseService.initialize();
    final restarted = AppStore();
    addTearDown(() async {
      await restarted.runtime.prepareForShutdown();
      restarted.dispose();
    });
    await restarted.runtime.initialize(hydrateHeavyData: false);

    final persisted = await SqliteMigrationManager.database!.customSelect(
      'SELECT status FROM inventory_batches WHERE id = ?',
      variables: [Variable<String>(batchId)],
    ).getSingle();
    expect(persisted.read<String>('status'), 'blocked');
  });
}
