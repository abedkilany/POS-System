import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/supplier_product_price.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('base and named price tiers persist independently and identical replay is a no-op', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-tier-product', code: 'W10-TIER', stock: 4, price: 14, cost: 5));

    await store.catalog.setDefaultProductBasePrice(
      productId: 'w10-tier-product', unitId: 'base', amount: 14,
      currencyCode: 'usd');
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-tier-product', priceListId: 'wholesale', amount: 11,
      currencyCode: 'USD');
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-tier-product', priceListId: 'wholesale_bulk', amount: 9,
      currencyCode: 'USD');
    final beforeReplay = await store.catalog.productPriceHistoryForProduct(
      'w10-tier-product');
    await store.catalog.setProductBasePriceForList(
      productId: 'w10-tier-product', priceListId: 'wholesale', amount: 11,
      currencyCode: ' usd ');

    expect(store.catalog.defaultProductPriceFor('w10-tier-product')!.baseAmount,
        14);
    expect(store.catalog.productPriceFor('w10-tier-product', 'wholesale')!
        .baseAmount, 11);
    expect(store.catalog.productPriceFor('w10-tier-product', 'wholesale_bulk')!
        .baseAmount, 9);
    expect((await store.catalog.productPriceHistoryForProduct(
      'w10-tier-product')).length, beforeReplay.length);
    final persisted = await SqliteMigrationManager.database!.customSelect(
      "SELECT price_list_id, base_amount, base_currency_code FROM product_prices "
      "WHERE product_id = 'w10-tier-product' ORDER BY price_list_id").get();
    expect(persisted.map((row) => row.data['price_list_id']).toSet(),
        {'retail', 'wholesale', 'wholesale_bulk'});
    expect(persisted.singleWhere((row) => row.data['price_list_id'] == 'wholesale')
        .data['base_amount'], 11);
    expect(persisted.singleWhere((row) => row.data['price_list_id'] == 'wholesale')
        .data['base_currency_code'], 'USD');
  });

  test('invalid price inputs leave both price and history unchanged', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-invalid-price', code: 'W10-INVALID', stock: 0, price: 20));
    final price = store.catalog.defaultProductPriceFor('w10-invalid-price')!;
    final beforeHistory = await store.catalog.productPriceHistoryForProduct(
      'w10-invalid-price');
    for (final amount in <double>[-0.01, double.nan, double.infinity]) {
      await expectLater(store.catalog.setDefaultProductBasePrice(
        productId: 'w10-invalid-price', unitId: 'base', amount: amount,
        currencyCode: 'USD'), throwsArgumentError);
    }
    expect(store.catalog.defaultProductPriceFor('w10-invalid-price')!.id,
        price.id);
    expect(store.catalog.defaultProductPriceFor('w10-invalid-price')!.baseAmount,
        20);
    expect((await store.catalog.productPriceHistoryForProduct(
      'w10-invalid-price')).length, beforeHistory.length);
  });

  test('currency override update and removal preserve the base tier', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-override', code: 'W10-OVERRIDE', stock: 0, price: 10));
    final retail = store.catalog.defaultProductPriceFor('w10-override')!;
    await store.catalog.setProductPriceOverride(
      productPriceId: retail.id, currencyCode: 'eur', amount: 8.25);
    final first = store.catalog.productPriceOverrideFor(retail, 'EUR')!;
    await store.catalog.setProductPriceOverride(
      productPriceId: retail.id, currencyCode: ' EUR ', amount: 8.5);
    final updated = store.catalog.productPriceOverrideFor(retail, 'eur')!;
    expect(updated.id, first.id);
    expect(updated.amount, 8.5);
    expect(store.catalog.productPriceOverrideFor(retail, 'GBP'), isNull);
    final persistedOverride = await SqliteMigrationManager.database!.customSelect(
      "SELECT amount, is_active FROM product_price_overrides "
      "WHERE product_price_id = '${retail.id}' AND currency_code = 'EUR'").getSingle();
    expect(persistedOverride.data['amount'], 8.5);
    expect(persistedOverride.data['is_active'], 1);
    await store.catalog.removeProductPriceOverride(retail.id, 'eur');
    await store.catalog.removeProductPriceOverride(retail.id, 'eur');
    expect(store.catalog.productPriceOverrideFor(retail, 'EUR')!.isActive, isFalse);
    expect(store.catalog.defaultProductPriceFor('w10-override')!.baseAmount, 10);
    final persistedRemoved = await SqliteMigrationManager.database!.customSelect(
      "SELECT amount, is_active FROM product_price_overrides "
      "WHERE product_price_id = '${retail.id}' AND currency_code = 'EUR'").getSingle();
    expect(persistedRemoved.data['amount'], 8.5);
    expect(persistedRemoved.data['is_active'], 0);
  });

  test('supplier price update retains a history step and deleting one supplier does not delete another', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-supplier-product', code: 'W10-SUP', stock: 0, price: 10));
    final a = SupplierProductPrice(id: 'w10-supplier-a',
      productId: 'w10-supplier-product', supplierId: 'supplier-a', cost: 3,
      currency: 'USD', isPreferred: true);
    final b = SupplierProductPrice(id: 'w10-supplier-b',
      productId: 'w10-supplier-product', supplierId: 'supplier-b', cost: 4,
      currency: 'USD');
    await store.commerce.addOrUpdateSupplierProductPrice(a);
    await store.commerce.addOrUpdateSupplierProductPrice(b);
    await store.commerce.addOrUpdateSupplierProductPrice(a.copyWith(cost: 3.5));

    final updated = store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-a')!;
    expect(updated.cost, 3.5);
    expect(updated.priceHistory.last.oldCost, 3);
    expect(updated.priceHistory.last.newCost, 3.5);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-b')!.cost, 4);
    await store.commerce.deleteSupplierProductPrice(a.id);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-a'), isNull);
    expect(store.commerce.supplierProductPriceFor(
      productId: 'w10-supplier-product', supplierId: 'supplier-b')!.cost, 4);
  });

  test('product price writes reject a denied products-edit session before changing durable state', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'w10-denied-price', code: 'W10-DENIED', stock: 0, price: 6));
    final price = store.catalog.defaultProductPriceFor('w10-denied-price')!;
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'w10-readonly', fullName: 'W10 readonly',
        username: 'w10-readonly', passwordHash: '', roleId: 'w10-no-role',
        extraPermissions: <String>{AppPermission.productsEdit},
        deniedPermissions: <String>{AppPermission.productsEdit}),
      currentRole: 'w10-no-role', permissions: <String>{}, rememberLogin: false);
    await expectLater(store.catalog.setDefaultProductBasePrice(
      productId: 'w10-denied-price', unitId: 'base', amount: 99,
      currencyCode: 'USD'), throwsStateError);
    await expectLater(store.catalog.setProductPriceOverride(
      productPriceId: price.id, currencyCode: 'EUR', amount: 88),
      throwsStateError);
    expect(store.catalog.defaultProductPriceFor('w10-denied-price')!.baseAmount,
        6);
    expect(store.catalog.productPriceOverrideFor(price, 'EUR'), isNull);
  });
}
