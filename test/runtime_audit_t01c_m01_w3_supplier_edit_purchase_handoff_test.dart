import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SUP002-CROSS_MODULE
  test('supplier edit is consumed by a new persisted purchase', () async {
    final store = await support.readyPhase5SqliteStore();
    const supplierId = 'm01-w3-sup002-edit-consumer';
    await store.commerce.addOrUpdateSupplier(
      Supplier(
        id: supplierId,
        name: 'Old W3 supplier name',
        nameEn: 'Old W3 supplier name',
        phone: '555-0202',
        address: 'Old supplier address',
        notes: 'Before edit',
      ),
    );
    final existing =
        store.commerce.suppliers.singleWhere((item) => item.id == supplierId);
    await store.commerce.addOrUpdateSupplier(existing.copyWith(
      name: 'Edited W3 supplier name',
      nameEn: 'Edited W3 supplier name',
      address: 'Updated supplier address',
      notes: 'After edit',
    ));
    final edited =
        store.commerce.suppliers.singleWhere((item) => item.id == supplierId);
    expect(edited.name, 'Edited W3 supplier name');
    expect(edited.address, 'Updated supplier address');

    await store.catalog.addOrUpdateProduct(
      Product(
        id: 'm01-w3-sup002-edit-product',
        code: 'M01-W3-SUP002-EDIT',
        name: 'Supplier handoff item',
        price: 20,
        cost: 10,
        stock: 5,
        category: 'Audit',
      ),
    );
    final purchase = await store.commerce.createPurchase(
      supplierId: edited.id,
      supplierName: edited.name,
      paymentStatus: 'credit',
      paymentMethod: 'Credit',
      items: const <PurchaseItem>[
        PurchaseItem(
          productId: 'm01-w3-sup002-edit-product',
          productName: 'Supplier handoff item',
          quantity: 2,
          unitCost: 13.5,
        ),
      ],
    );

    final persistedPurchase = await SqliteMigrationManager.database!
        .customSelect(
      'SELECT supplier_id, supplier_name, status FROM purchases WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(purchase.id)],
    ).getSingle();
    expect(persistedPurchase.read<String>('supplier_id'), supplierId);
    expect(persistedPurchase.read<String>('supplier_name'),
        'Edited W3 supplier name');
    expect(persistedPurchase.read<String>('status').toLowerCase(), 'received');
  });
}
