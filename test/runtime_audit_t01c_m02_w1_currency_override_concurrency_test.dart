import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 concurrent currency overrides for one price both persist', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const permissions = {AppPermission.productsCreate, AppPermission.productsEdit};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-override-concurrent-editor',
        fullName: 'Override concurrent editor',
        username: 'm02-w1-override-concurrent-editor',
        passwordHash: '',
        roleId: 'm02-w1-override-concurrent-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Override concurrent editor',
      permissions: permissions,
      rememberLogin: false,
    );
    final product = support.phase5Product(
      id: 'm02-w1-override-concurrent-product',
      code: 'M02-W1-OVERRIDE-CONCURRENT',
      name: 'Concurrent override item',
      stock: 0,
      price: 10,
    );
    await store.catalog.addOrUpdateProduct(product);
    final price = store.catalog.defaultProductPriceFor(product.id)!;

    await Future.wait([
      store.catalog.setProductPriceOverride(
        productPriceId: price.id,
        currencyCode: 'LBP',
        amount: 180000,
      ),
      store.catalog.setProductPriceOverride(
        productPriceId: price.id,
        currencyCode: 'EUR',
        amount: 2.25,
      ),
    ]);

    final cachedLbp = store.catalog.productPriceOverrideFor(price, 'LBP');
    final cachedEur = store.catalog.productPriceOverrideFor(price, 'EUR');
    expect(cachedLbp?.amount, 180000);
    expect(cachedLbp?.isActive, isTrue);
    expect(cachedEur?.amount, 2.25);
    expect(cachedEur?.isActive, isTrue);
    final durable = await BusinessSqliteStore.readProductPriceOverrides(db);
    final persisted = durable.where((item) => item.productPriceId == price.id).toList();
    expect(persisted, hasLength(2));
    expect(persisted.singleWhere((item) => item.currencyCode == 'LBP').amount, 180000);
    expect(persisted.singleWhere((item) => item.currencyCode == 'EUR').amount, 2.25);
  });
}
