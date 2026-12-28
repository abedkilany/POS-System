import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('overlapping receipt of one draft commits one complete purchase receipt',
      () async {
    final store = await support.readyPhase5SqliteStore();
    const productId = 'r12-pur005-concurrent-product';
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: productId,
      code: 'R12-PUR005',
      name: 'Concurrent receipt fixture',
      stock: 0,
      price: 10,
      cost: 4,
    ));
    final draft = await store.commerce.createPurchase(
      supplierId: 'r12-pur005-supplier',
      supplierName: 'Concurrent receipt supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: productId,
          productName: 'Concurrent receipt fixture',
          quantity: 2,
          unitCost: 4,
        ),
      ],
      receiveNow: false,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    final db = SqliteMigrationManager.database!;

    final outcomes = await Future.wait<void>(<Future<void>>[
      store.commerce.receivePurchase(draft.id),
      store.commerce.receivePurchase(draft.id),
    ]);
    expect(outcomes, hasLength(2));

    Future<List<Map<String, Object?>>> readRows(String sql) async =>
        (await db.customSelect(sql, variables: <Variable<Object>>[
          Variable<String>(draft.id),
        ]).get())
            .map((row) => Map<String, Object?>.from(row.data))
            .toList();

    final purchaseRows = await readRows(
      'SELECT * FROM purchases WHERE id = ?',
    );
    final itemRows = await readRows(
      'SELECT * FROM purchase_items WHERE purchase_id = ?',
    );
    final movementRows = await readRows(
      "SELECT * FROM stock_movements WHERE movement_type = 'purchase_receive' AND reference_id = ? AND deleted_at = '' ORDER BY id",
    );
    final journalRows = await readRows(
      "SELECT * FROM journal_entries WHERE reference_type = 'purchase' AND reference_id = ? AND status = 'posted' AND deleted_at = '' ORDER BY id",
    );
    final ledgerRows = await readRows(
      'SELECT * FROM account_transactions WHERE reference_id = ? ORDER BY id',
    );
    final eventRows = await readRows(
      "SELECT * FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'receive' ORDER BY id",
    );
    expect(purchaseRows, hasLength(1));
    expect(purchaseRows.single['status'], 'Received');
    expect(itemRows, hasLength(1));
    expect(movementRows, hasLength(1));
    expect(journalRows, hasLength(1));
    expect(ledgerRows, hasLength(1));
    expect(eventRows, hasLength(1));
    expect(eventRows.single['is_synced'], 1);
    expect(await store.inventory.totalStockFromSqlite(productId), 2);
    expect(
      store.sync.changes.where((change) =>
          change.entityType == 'purchase' &&
          change.entityId == draft.id &&
          change.operation == 'receive'),
      hasLength(1),
    );
  });
}
