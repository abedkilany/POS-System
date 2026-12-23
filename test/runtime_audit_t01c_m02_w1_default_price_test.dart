import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 default product price reaches pricing consumer and SQLite', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const permissions = {AppPermission.productsCreate};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-price-editor',
        fullName: 'Price editor',
        username: 'm02-w1-price-editor',
        passwordHash: '',
        roleId: 'm02-w1-price-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Price editor',
      permissions: permissions,
      rememberLogin: false,
    );
    final product = support.phase5Product(
      id: 'm02-w1-priced-product',
      code: 'M02-W1-PRICE',
      name: 'Priced item',
      stock: 0,
      price: 3,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.setDefaultProductBasePrice(
      productId: product.id,
      unitId: 'base',
      amount: 27.5,
      currencyCode: 'usd',
    );

    // Read the current catalog/pricing view, then independently query SQLite.
    final consumerPrice = store.catalog.defaultProductPriceFor(product.id);
    expect(consumerPrice, isNotNull);
    expect(consumerPrice!.baseAmount, 27.5);
    expect(consumerPrice.baseCurrencyCode, 'USD');
    expect(store.catalog.defaultProductUsdPrice(product), 27.5);
    final durablePrices = await BusinessSqliteStore.readProductPrices(db);
    final persisted = durablePrices.singleWhere((item) => item.id == consumerPrice.id);
    expect(persisted.productId, product.id);
    expect(persisted.priceListId, consumerPrice.priceListId);
    expect(persisted.unitId, 'base');
    expect(persisted.baseAmount, 27.5);
    expect(persisted.baseCurrencyCode, 'USD');
    final history = await BusinessSqliteStore.readProductPriceHistory(
      db,
      productId: product.id,
    );
    expect(history, hasLength(1));
    expect(history.single.productPriceId, consumerPrice.id);
    expect(history.single.newAmount, 27.5);
    expect(history.single.currencyCode, 'USD');
  });
}
