import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';
import 'package:ventio/core/snapshot/unified_snapshot.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 default product price reaches pricing consumer and SQLite', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const permissions = {AppPermission.productsCreate, AppPermission.productsEdit};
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
    final priceHistory = history.singleWhere(
      (entry) => entry.productId == product.id
          && entry.priceListId == consumerPrice.priceListId
          && entry.unitId == 'base',
    );
    expect(priceHistory.oldAmount, 3);
    expect(priceHistory.newAmount, 27.5);
    expect(priceHistory.currencyCode, 'USD');
    expect(priceHistory.changeType, 'manual');
  });

  test('M02-W1 default price and history appear in the pricing snapshot section', () async {
    final store = await support.readyPhase5SqliteStore();
    const permissions = {AppPermission.productsCreate, AppPermission.productsEdit};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-snapshot-price-editor',
        fullName: 'Snapshot price editor',
        username: 'm02-w1-snapshot-price-editor',
        passwordHash: '',
        roleId: 'm02-w1-snapshot-price-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Snapshot price editor',
      permissions: permissions,
      rememberLogin: false,
    );
    final product = support.phase5Product(
      id: 'm02-w1-snapshot-priced-product',
      code: 'M02-W1-SNAPSHOT-PRICE',
      name: 'Snapshot price item',
      stock: 0,
      price: 3,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.setDefaultProductBasePrice(
      productId: product.id,
      unitId: 'base',
      amount: 27.5,
      currencyCode: 'USD',
    );

    final chunks = await store.sync.exportSnapshotChunks(
      sectionIds: {UnifiedSnapshotCatalog.productsCustomersSuppliers.id},
    );
    final payload = store.sync.snapshotPayloadFromChunks(chunks);
    final prices = payload['productPrices'] as List<dynamic>;
    final price = prices
        .cast<Map<String, dynamic>>()
        .singleWhere((row) => row['productId'] == product.id && row['unitId'] == 'base');
    expect(price['baseAmount'], 27.5);
    expect(price['baseCurrencyCode'], 'USD');
    final history = payload['productPriceHistory'] as List<dynamic>;
    final entry = history
        .cast<Map<String, dynamic>>()
        .singleWhere((row) => row['productId'] == product.id && row['unitId'] == 'base');
    expect(entry['oldAmount'], 3);
    expect(entry['newAmount'], 27.5);
    expect(entry['currencyCode'], 'USD');
  });
}
