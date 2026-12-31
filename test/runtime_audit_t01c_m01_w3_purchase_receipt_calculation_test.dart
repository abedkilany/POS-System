import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  test('receiving draft applies planned partial payment and line cost',
      () async {
    final store = await support.readyPhase5SqliteStore();
    addTearDown(support.shutdownPhase5SqliteStoreForTesting);
    const productId = 'm01-w3-pur005-calculation-product';
    const supplierId = 'm01-w3-pur005-calculation-supplier';
    final database = SqliteMigrationManager.database!;

    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-PUR005-CALC',
        name: 'Receipt calculation item',
        stock: 0,
        price: 15,
        cost: 4,
      ),
    );
    await store.commerce.addOrUpdateSupplier(
      const Supplier(
        id: supplierId,
        name: 'Receipt calculation supplier',
        phone: '',
        address: '',
        notes: '',
      ),
    );
    final draft = await store.commerce.createPurchase(
      supplierId: supplierId,
      supplierName: 'Receipt calculation supplier',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: productId,
          productName: 'Receipt calculation item',
          quantity: 2,
          unitCost: 6,
        ),
      ],
      receiveNow: false,
      paymentStatus: 'partial',
      paymentMethod: 'Cash',
      paidAmount: 5,
    );
    expect(draft.subtotal, 12);
    expect(draft.paidAmount, 5);

    await store.commerce.receivePurchase(draft.id);

    final persisted = await database.customSelect(
      'SELECT status, subtotal, paid_amount, payment_status '
      'FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).getSingle();
    final line = await database.customSelect(
      'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).getSingle();
    final movements = await database.customSelect(
      'SELECT quantity, unit_cost, movement_type FROM stock_movements '
      'WHERE reference_id = ? AND deleted_at = \'\'',
      variables: <Variable<Object>>[Variable<String>(draft.id)],
    ).get();
    final paymentRows = await database.customSelect(
      'SELECT debit, credit FROM account_transactions '
      'WHERE reference_id LIKE ? AND deleted_at = \'\'',
      variables: <Variable<Object>>[Variable<String>('${draft.id}%')],
    ).get();

    expect(persisted.read<String>('status'), 'Received');
    expect(persisted.read<double>('subtotal'), 12);
    expect(persisted.read<double>('paid_amount'), 5);
    expect(persisted.read<String>('payment_status'), 'partial');
    expect(line.read<double>('quantity'), 2);
    expect(line.read<double>('unit_cost'), 6);
    expect(await store.inventory.totalStockFromSqlite(productId), 2);
    expect(movements, hasLength(1));
    expect(movements.single.read<double>('quantity'), 2);
    expect(movements.single.read<double>('unit_cost'), 6);
    expect(movements.single.read<String>('movement_type'), 'purchase_receive');
    expect(
      paymentRows.fold<double>(
        0,
        (sum, row) => sum + row.read<double>('debit'),
      ),
      5,
    );
  });
}
