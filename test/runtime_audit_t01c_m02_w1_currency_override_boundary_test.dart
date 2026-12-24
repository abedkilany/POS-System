import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 blank override currency leaves pricing state unchanged', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const permissions = {AppPermission.productsCreate, AppPermission.productsEdit};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-override-boundary-editor',
        fullName: 'Override boundary editor',
        username: 'm02-w1-override-boundary-editor',
        passwordHash: '',
        roleId: 'm02-w1-override-boundary-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Override boundary editor',
      permissions: permissions,
      rememberLogin: false,
    );
    final product = support.phase5Product(
      id: 'm02-w1-override-boundary-product',
      code: 'M02-W1-OVERRIDE-BOUNDARY',
      name: 'Override boundary item',
      stock: 0,
      price: 10,
    );
    await store.catalog.addOrUpdateProduct(product);
    final price = store.catalog.defaultProductPriceFor(product.id)!;
    final originalCachedPrice = price.toJson();
    final originalPrices = (await BusinessSqliteStore.readProductPrices(db))
        .where((row) => row.productId == product.id)
        .map((row) => row.toJson())
        .toList();
    final originalOverrides = (await BusinessSqliteStore.readProductPriceOverrides(db))
        .where((row) => row.productPriceId == price.id)
        .map((row) => row.toJson())
        .toList();

    await expectLater(
      store.catalog.setProductPriceOverride(
        productPriceId: price.id,
        currencyCode: '   ',
        amount: 500,
      ),
      throwsArgumentError,
    );

    expect(store.catalog.productPriceOverrides.where((row) => row.productPriceId == price.id), isEmpty);
    expect(store.catalog.defaultProductPriceFor(product.id)?.toJson(), originalCachedPrice);
    final finalPrices = (await BusinessSqliteStore.readProductPrices(db))
        .where((row) => row.productId == product.id)
        .map((row) => row.toJson())
        .toList();
    final finalOverrides = (await BusinessSqliteStore.readProductPriceOverrides(db))
        .where((row) => row.productPriceId == price.id)
        .map((row) => row.toJson())
        .toList();
    expect(finalPrices, equals(originalPrices));
    expect(finalOverrides, equals(originalOverrides));
  });
}
