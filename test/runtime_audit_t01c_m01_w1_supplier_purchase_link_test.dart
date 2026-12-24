import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'm01-w1-supplier-purchase-product',
      code: 'W1-SPUR',
      stock: 0,
      price: 12,
      cost: 5,
    ));
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'purchase keeps the created supplier identity and item relationship',
    () async {
      const supplierId = 'm01-w1-supplier-purchase';
      await store.commerce.addOrUpdateSupplier(
        Supplier(
          id: supplierId,
          name: 'W1 Linked Supplier',
          phone: '555-7100',
          address: '71 W1 Supplier Road',
          notes: 'Purchase link witness',
        ),
      );

      final purchase = await store.commerce.createPurchase(
        supplierId: supplierId,
        supplierName: 'W1 Linked Supplier',
        receiveNow: true,
        paymentStatus: 'credit',
        paymentMethod: 'Credit',
        items: const <PurchaseItem>[
          PurchaseItem(
            productId: 'm01-w1-supplier-purchase-product',
            productName: 'W1 Supplier Purchase Product',
            quantity: 2,
            unitCost: 5,
          ),
        ],
      );

      expect(purchase.supplierId, supplierId);
      expect(purchase.supplierName, 'W1 Linked Supplier');
      expect(purchase.items, hasLength(1));
      expect(purchase.items.single.productId, 'm01-w1-supplier-purchase-product');
      expect(purchase.items.single.quantity, 2);
      final stored = store.commerce.purchases
          .where((item) => item.id == purchase.id)
          .toList();
      expect(stored, hasLength(1));
      expect(stored.single.supplierId, supplierId);
    },
  );
}
