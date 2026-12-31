import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test('receiving an already received purchase is a durable no-op', () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final database = SqliteMigrationManager.database!;
    const productId = 'm01-w3-pur005-boundary-product';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-PUR005-BOUNDARY',
        name: 'Received purchase boundary item',
        stock: 0,
        price: 15,
        cost: 6,
      ),
    );

    final purchase = await store.commerce.createPurchase(
      supplierId: 'm01-w3-pur005-boundary-supplier',
      supplierName: 'Received purchase boundary supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: productId,
          productName: 'Received purchase boundary item',
          quantity: 2,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(await store.inventory.totalStockFromSqlite(productId), 2);

    Future<Map<String, Object?>> snapshot() async {
      final purchaseRow = await database.customSelect(
        'SELECT status, version, deleted_at FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final stock = await database.customSelect(
        'SELECT COUNT(*) AS n FROM stock_movements WHERE reference_id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      final journals = await database.customSelect(
        'SELECT COUNT(*) AS n FROM journal_entries WHERE reference_id LIKE ?',
        variables: <Variable<Object>>[Variable<String>('${purchase.id}%')],
      ).getSingle();
      final sync = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'purchase' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).getSingle();
      return <String, Object?>{
        'status': purchaseRow.read<String>('status'),
        'version': purchaseRow.read<int>('version'),
        'deletedAt': purchaseRow.read<String>('deleted_at'),
        'stock': stock.read<int>('n'),
        'journals': journals.read<int>('n'),
        'sync': sync.read<int>('n'),
        'quantity': await store.inventory.totalStockFromSqlite(productId),
      };
    }

    final before = await snapshot();
    await store.commerce.receivePurchase(purchase.id);
    final after = await snapshot();

    expect(before['status'], 'Received');
    expect(before['deletedAt'], '');
    expect(before['stock'], greaterThan(0));
    expect(before['journals'], greaterThan(0));
    expect(before['sync'], greaterThan(0));
    expect(after, before);
  });
}
