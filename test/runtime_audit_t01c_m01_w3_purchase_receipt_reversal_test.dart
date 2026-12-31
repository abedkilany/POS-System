import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test('purchase cancellation reverses a received purchase and its stock',
      () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    final database = SqliteMigrationManager.database!;
    const productId = 'm01-w3-pur005-reversal-product';
    const supplierId = 'm01-w3-pur005-reversal-supplier';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-PUR005-REVERSAL',
        name: 'Purchase receipt reversal item',
        stock: 0,
        price: 14,
        cost: 6,
      ),
    );
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: supplierId,
        name: 'Purchase receipt reversal supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    final purchase = await store.commerce.createPurchase(
      supplierId: supplierId,
      supplierName: 'Purchase receipt reversal supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: productId,
          productName: 'Purchase receipt reversal item',
          quantity: 2,
          unitCost: 6,
        ),
      ],
      receiveNow: true,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
    );
    expect(await store.inventory.totalStockFromSqlite(productId), 2);

    await store.commerce.cancelPurchase(
      purchase.id,
      reason: 'M01 W3 receipt reversal witness',
    );

    final persisted = await database.customSelect(
      'SELECT status, reversal_applied FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    final movements = await database.customSelect(
      'SELECT movement_type, quantity FROM stock_movements '
      'WHERE reference_id = ? AND deleted_at = \'\' ORDER BY created_at, id',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).get();
    expect(persisted.read<String>('status'), 'Cancelled');
    expect(persisted.read<int>('reversal_applied'), 1);
    expect(movements.map((row) => row.read<String>('movement_type')),
        containsAll(<String>['purchase_receive', 'purchase_cancel']));
    expect(
      movements.fold<double>(0, (sum, row) => sum + row.read<double>('quantity')),
      0,
    );
    expect(await store.inventory.totalStockFromSqlite(productId), 0);
  });
}
