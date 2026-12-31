import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/snapshot/unified_snapshot.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 currency price override converts through pricing consumer', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const permissions = {
      AppPermission.settingsManage,
      AppPermission.productsCreate,
      AppPermission.productsEdit,
    };
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-currency-price-editor',
        fullName: 'Currency price editor',
        username: 'm02-w1-currency-price-editor',
        passwordHash: '',
        roleId: 'm02-w1-currency-price-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Currency price editor',
      permissions: permissions,
      rememberLogin: false,
    );
    await store.runtime.updateStoreProfile(
      store.runtime.profile.copyWith(
        usdToLbpRate: 90000,
        defaultSaleInvoiceCurrency: 'LBP',
      ),
    );
    final product = support.phase5Product(
      id: 'm02-w1-currency-override-product',
      code: 'M02-W1-OVERRIDE',
      name: 'Currency override item',
      stock: 0,
      price: 3,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.setDefaultProductBasePrice(
      productId: product.id,
      unitId: 'base',
      amount: 3,
      currencyCode: 'USD',
    );
    final price = store.catalog.defaultProductPriceFor(product.id)!;
    await store.catalog.setProductPriceOverride(
      productPriceId: price.id,
      currencyCode: 'lbp',
      amount: 180000,
    );

    final effectiveOverride = store.catalog.productPriceOverrideFor(price, 'LBP');
    expect(effectiveOverride, isNotNull);
    expect(effectiveOverride!.amount, 180000);
    expect(effectiveOverride.currencyCode, 'LBP');
    // 180,000 LBP / 90,000 LBP per USD = $2.00.
    expect(store.catalog.defaultProductUsdPrice(product), 2);
    final durable = await BusinessSqliteStore.readProductPriceOverrides(db);
    final persisted = durable.singleWhere((item) => item.id == effectiveOverride.id);
    expect(persisted.productPriceId, price.id);
    expect(persisted.currencyCode, 'LBP');
    expect(persisted.amount, 180000);
    expect(persisted.isActive, isTrue);
  });

  test('M02-W1 currency override appears in product pricing snapshot', () async {
    final store = await support.readyPhase5SqliteStore();
    const permissions = {
      AppPermission.settingsManage,
      AppPermission.productsCreate,
      AppPermission.productsEdit,
    };
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-override-snapshot-editor',
        fullName: 'Override snapshot editor',
        username: 'm02-w1-override-snapshot-editor',
        passwordHash: '',
        roleId: 'm02-w1-override-snapshot-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Override snapshot editor',
      permissions: permissions,
      rememberLogin: false,
    );
    final product = support.phase5Product(
      id: 'm02-w1-override-snapshot-product',
      code: 'M02-W1-OVERRIDE-SNAPSHOT',
      name: 'Override snapshot item',
      stock: 0,
      price: 3,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.setDefaultProductBasePrice(
      productId: product.id,
      unitId: 'base',
      amount: 3,
      currencyCode: 'USD',
    );
    final price = store.catalog.defaultProductPriceFor(product.id)!;
    await store.catalog.setProductPriceOverride(
      productPriceId: price.id,
      currencyCode: 'LBP',
      amount: 180000,
    );

    final chunks = await store.sync.exportSnapshotChunks(
      sectionIds: {UnifiedSnapshotCatalog.productsCustomersSuppliers.id},
    );
    final payload = store.sync.snapshotPayloadFromChunks(chunks);
    final overrides = payload['productPriceOverrides'] as List<dynamic>;
    final override = overrides
        .cast<Map<String, dynamic>>()
        .singleWhere((row) => row['productPriceId'] == price.id && row['currencyCode'] == 'LBP');
    expect(override['amount'], 180000);
    expect(override['isActive'], isTrue);
  });
}
