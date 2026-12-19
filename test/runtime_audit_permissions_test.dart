import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('restricted session cannot change prices, settings or post sales', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'audit-p', code: 'AUD-P', stock: 0, price: 10, cost: 4));
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'audit-viewer', fullName: 'Audit viewer',
        username: 'audit-viewer', passwordHash: '', roleId: 'audit-no-role'),
      currentRole: 'audit-no-role', permissions: <String>{}, rememberLogin: false);
    expect(store.security.hasPermission(AppPermission.productsEdit), isFalse);
    await expectLater(store.catalog.setProductBasePriceForList(
      productId: 'audit-p', priceListId: 'retail', amount: 99, currencyCode: 'USD'),
      throwsStateError);
    await expectLater(store.runtime.updateStoreProfile(
      store.runtime.profile.copyWith(allowNegativeStock: true)), throwsStateError);
    await expectLater(store.commerce.createSale(customerName: 'Customer',
      paymentMethod: 'Credit', paymentStatus: 'credit', items: const [
        SaleItem(productId: 'audit-p', productName: 'Coffee', quantity: 1, unitPrice: 10)
      ]), throwsStateError);
    expect(store.catalog.productPriceFor('audit-p', 'retail')!.baseAmount, 10);
    expect(store.runtime.profile.allowNegativeStock, isFalse);
    final row = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM sales').getSingle();
    expect((row.data['n'] as num).toInt(), 0);
  });

  test('explicit permission permits pricing while unrelated actions stay denied', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'audit-p', code: 'AUD-P', stock: 0, price: 10, cost: 4));
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'audit-editor', fullName: 'Audit editor',
        username: 'audit-editor', passwordHash: '', roleId: 'audit-no-role',
        extraPermissions: <String>{AppPermission.productsEdit}),
      currentRole: 'audit-no-role', permissions: <String>{}, rememberLogin: false);
    await store.catalog.setProductBasePriceForList(productId: 'audit-p',
      priceListId: 'retail', amount: 11, currencyCode: 'USD');
    expect(store.catalog.productPriceFor('audit-p', 'retail')!.baseAmount, 11);
    await expectLater(store.runtime.updateStoreProfile(
      store.runtime.profile.copyWith(allowNegativeStock: true)), throwsStateError);
  });

  test('explicit denial overrides an extra permission', () async {
    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(support.phase5Product(
      id: 'audit-p', code: 'AUD-P', stock: 0, price: 10, cost: 4));
    await store.security.applySessionUser(
      activeUser: const AppUser(id: 'audit-denied', fullName: 'Audit denied',
        username: 'audit-denied', passwordHash: '', roleId: 'audit-no-role',
        extraPermissions: <String>{AppPermission.productsEdit},
        deniedPermissions: <String>{AppPermission.productsEdit}),
      currentRole: 'audit-no-role', permissions: <String>{}, rememberLogin: false);
    await expectLater(store.catalog.setProductBasePriceForList(
      productId: 'audit-p', priceListId: 'retail', amount: 99, currencyCode: 'USD'),
      throwsStateError);
    expect(store.catalog.productPriceFor('audit-p', 'retail')!.baseAmount, 10);
  });
}
