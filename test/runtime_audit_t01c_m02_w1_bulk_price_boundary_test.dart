import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 invalid bulk decrease preserves cached and SQLite price', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const permissions = {AppPermission.productsCreate, AppPermission.productsEdit};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-bulk-boundary-editor',
        fullName: 'Bulk boundary editor',
        username: 'm02-w1-bulk-boundary-editor',
        passwordHash: '',
        roleId: 'm02-w1-bulk-boundary-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Bulk boundary editor',
      permissions: permissions,
      rememberLogin: false,
    );
    final product = support.phase5Product(
      id: 'm02-w1-bulk-boundary-product',
      code: 'M02-W1-BULK-BOUNDARY',
      name: 'Boundary price item',
      stock: 0,
      price: 10,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.setProductBasePriceForList(
      productId: product.id,
      priceListId: 'retail',
      amount: 8,
      currencyCode: 'USD',
    );
    final initialHistory = await BusinessSqliteStore.readProductPriceHistory(
      db,
      productId: product.id,
    );
    final initialPrice = (await BusinessSqliteStore.readProductPrices(db))
        .singleWhere((row) => row.productId == product.id && row.priceListId == 'retail');
    expect(initialPrice.baseAmount, 8);

    await expectLater(
      store.catalog.bulkAdjustProductPrices(
        productIds: [product.id],
        priceListId: 'retail',
        percentage: 101,
        increase: false,
      ),
      throwsArgumentError,
    );

    expect(store.catalog.productPriceFor(product.id, 'retail')?.baseAmount, 8);
    final durablePrice = (await BusinessSqliteStore.readProductPrices(db))
        .singleWhere((row) => row.productId == product.id && row.priceListId == 'retail');
    expect(durablePrice.baseAmount, 8);
    final finalHistory = await BusinessSqliteStore.readProductPriceHistory(
      db,
      productId: product.id,
    );
    expect(finalHistory.length, initialHistory.length);
    expect(finalHistory.map((entry) => entry.toJson()),
        unorderedEquals(initialHistory.map((entry) => entry.toJson())));
  });
}
