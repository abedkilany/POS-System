import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/domain/sale_cart.dart';
import 'package:ventio/models/product.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('cart quantity change recalculates amounts and remains a draft-only edit',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final product = support.phase5Product(
      id: 'm01-w2-sale-cart-quantity',
      code: 'M01-W2-SALE-CART-QUANTITY',
      name: 'M01 W2 sale cart quantity item',
      stock: 8,
      price: 11,
      cost: 4,
    );
    await store.catalog.addOrUpdateProduct(product);
    final cart = SaleCart();
    cart.add(
      product,
      const ProductSaleUnit(
        id: 'base',
        name: '',
        conversionToBase: 1,
        price: 11,
        isDefault: true,
      ),
    );

    final needsCorrection = cart.changeQuantity(0, 3);

    expect(needsCorrection, isFalse);
    expect(cart.items.single.quantity, 3);
    expect(cart.items.single.lineTotal, 33);
    expect(cart.subtotal, 33);
    expect(cart.totals(discount: 0).revenue, 33);
    expect(cart.totals(discount: 0).cost, 12);
    expect(store.commerce.sales, isEmpty);
    final persistedMovements = await SqliteMigrationManager.database!
        .customSelect(
          'SELECT COUNT(*) AS count FROM stock_movements WHERE product_id = ?',
          variables: <Variable<Object>>[
            Variable<String>(product.id),
          ],
        )
        .getSingle();
    expect(persistedMovements.read<int>('count'), 0);

    cart.changeQuantity(0, 0);
    expect(cart.items.single.quantity, 1);
    expect(cart.items.single.lineTotal, 11);
    expect(store.commerce.sales, isEmpty);
  });
}
