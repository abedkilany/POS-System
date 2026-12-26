import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('received purchase and stock receipt survive SQLite reopening',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'm01-w3-pur005-restart-product';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-PUR005-RESTART',
        name: 'Receipt restart item',
        stock: 0,
        price: 17,
        cost: 6,
      ),
    );
    final purchase = await store.commerce.createPurchase(
      supplierId: 'm01-w3-pur005-restart-supplier',
      supplierName: 'Receipt restart supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: productId,
          productName: 'Receipt restart item',
          quantity: 4,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    await support.shutdownPhase5SqliteStoreForTesting();

    final reopened =
        await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    final database = SqliteMigrationManager.database;
    if (!reopened.sqliteFoundationReady || database == null) {
      throw StateError('The isolated purchase receipt database did not reopen.');
    }
    await LocalDatabaseService.useSqliteDatabaseForTesting(database);
    await LocalDatabaseService.initialize();

    final persistedPurchase = await database.customSelect(
      'SELECT status, version FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    final persistedProduct = await database.customSelect(
      'SELECT stock FROM products WHERE id = ? AND deleted_at = \'\'',
      variables: <Variable<Object>>[Variable<String>(productId)],
    ).getSingle();
    final receipt = await database.customSelect(
      "SELECT movement_type, quantity FROM stock_movements "
      "WHERE reference_id = ? AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).get();
    final sync = await database.customSelect(
      "SELECT operation FROM sync_events "
      "WHERE entity_type = 'purchase' AND entity_id = ?",
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).get();

    expect(persistedPurchase.read<String>('status'), 'Received');
    expect(persistedPurchase.read<int>('version'), greaterThan(0));
    expect(persistedProduct.read<double>('stock'), 4);
    expect(receipt, hasLength(1));
    expect(receipt.single.read<String>('movement_type'), 'purchase_receive');
    expect(receipt.single.read<double>('quantity'), 4);
    expect(sync.map((row) => row.read<String>('operation')), contains('receive'));
  });
}
