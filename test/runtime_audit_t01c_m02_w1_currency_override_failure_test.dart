import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 failed override write exposes cache before durable row', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const permissions = {AppPermission.productsCreate, AppPermission.productsEdit};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-override-failure-editor',
        fullName: 'Override failure editor',
        username: 'm02-w1-override-failure-editor',
        passwordHash: '',
        roleId: 'm02-w1-override-failure-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Override failure editor',
      permissions: permissions,
      rememberLogin: false,
    );
    final product = support.phase5Product(
      id: 'm02-w1-override-failure-product',
      code: 'M02-W1-OVERRIDE-FAILURE',
      name: 'Override failure item',
      stock: 0,
      price: 10,
    );
    await store.catalog.addOrUpdateProduct(product);
    final price = store.catalog.defaultProductPriceFor(product.id)!;
    await db.customStatement('''
      CREATE TEMP TRIGGER m02_w1_abort_product_price_override
      BEFORE INSERT ON product_price_overrides
      BEGIN SELECT RAISE(ABORT, 'm02-w1 injected override failure'); END
    ''');
    try {
      await expectLater(
        store.catalog.setProductPriceOverride(
          productPriceId: price.id,
          currencyCode: 'LBP',
          amount: 180000,
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('m02-w1 injected override failure'))),
      );
      final cached = store.catalog.productPriceOverrideFor(price, 'LBP');
      expect(cached, isNotNull);
      expect(cached!.amount, 180000);
      expect(cached.isActive, isTrue);
      final durable = await BusinessSqliteStore.readProductPriceOverrides(db);
      expect(durable.where((item) => item.productPriceId == price.id && item.currencyCode == 'LBP'), isEmpty);
      final rawDurableRows = await db.customSelect(
        '''SELECT id, amount, is_active FROM product_price_overrides
           WHERE product_price_id = ? AND currency_code = 'LBP'
             AND deleted_at = ?''',
        variables: <Variable<Object>>[
          Variable<String>(price.id),
          const Variable<String>(''),
        ],
      ).get();
      expect(rawDurableRows, isEmpty);
    } finally {
      await db.customStatement('DROP TRIGGER m02_w1_abort_product_price_override');
    }
  });
}
