import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/sale_item.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  test('AUX-004 cleanup preserves a tombstone referenced by a posted sale',
      () async {
    final fixture = await M03Fixture.open();
    addTearDown(fixture.close);
    const productId = 'm03-cleanup-sale-reference';
    var product = Product(
      id: productId,
      name: 'M03 sale referenced product',
      code: 'M03-SALE-REF',
      price: 12,
      cost: 5,
      stock: 2,
      category: 'M03',
    );
    await fixture.store.catalog.addOrUpdateProduct(product);
    final sale = await fixture.store.commerce.createSale(
      customerName: 'M03 cleanup reference customer',
      paymentMethod: 'Credit',
      paymentStatus: 'credit',
      items: const <SaleItem>[
        SaleItem(
          productId: productId,
          productName: 'M03 sale referenced product',
          quantity: 1,
          unitPrice: 12,
        ),
      ],
    );
    product = product.copyWith(
      stock: 1,
      deletedAt: DateTime.now().subtract(const Duration(days: 31)),
    );
    await fixture.store.catalog.addOrUpdateProduct(product);
    await fixture.store.sync.markAllChangesSynced();

    expect(await fixture.store.sync.cleanupSoftDeletedRecords(), 0);
    final retained = fixture.store.catalog.allProductsForDiagnostics
        .singleWhere((item) => item.id == productId);
    expect(retained.deletedAt, product.deletedAt);
    final retainedSale = fixture.store.commerce.sales
        .singleWhere((item) => item.id == sale.id);
    expect(retainedSale.items.single.productId, productId);
    expect(retainedSale.items.single.quantity, 1);
  });
}
