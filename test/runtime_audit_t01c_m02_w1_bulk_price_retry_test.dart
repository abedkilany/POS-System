import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/product.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  test('M02-W1 repeated bulk price request records each adjustment', () async {
    final store = await support.readyPhase5SqliteStore();
    const permissions = {AppPermission.productsCreate, AppPermission.productsEdit};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-bulk-retry-editor',
        fullName: 'Bulk retry editor',
        username: 'm02-w1-bulk-retry-editor',
        passwordHash: '',
        roleId: 'm02-w1-bulk-retry-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Bulk retry editor',
      permissions: permissions,
      rememberLogin: false,
    );
    final product = support.phase5Product(
      id: 'm02-w1-bulk-retry-product',
      code: 'M02-W1-BULK-RETRY',
      name: 'M02 W1 bulk retry product',
      stock: 0,
      price: 10,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.setProductBasePriceForList(
      productId: product.id,
      priceListId: 'retail',
      amount: 10,
      currencyCode: 'USD',
    );

    final first = await store.catalog.bulkAdjustProductPrices(
      productIds: [product.id],
      priceListId: 'retail',
      percentage: 20,
      increase: true,
    );
    await Future<void>.delayed(const Duration(milliseconds: 2));
    final second = await store.catalog.bulkAdjustProductPrices(
      productIds: [product.id],
      priceListId: 'retail',
      percentage: 20,
      increase: true,
    );

    expect(first.updatedCount, 1);
    expect(second.updatedCount, 1);
    expect(first.batchId, isNot(second.batchId));
    expect(store.catalog.productPriceFor(product.id, 'retail')?.baseAmount, 14.4);

    final database = SqliteMigrationManager.database!;
    final durablePrices = await BusinessSqliteStore.readProductPrices(database);
    expect(
      durablePrices.singleWhere(
        (row) => row.productId == product.id && row.priceListId == 'retail',
      ).baseAmount,
      14.4,
    );
    final history = await BusinessSqliteStore.readProductPriceHistory(
      database,
      productId: product.id,
    );
    final retryEntries = history.where(
      (entry) => entry.batchId == first.batchId || entry.batchId == second.batchId,
    ).toList();
    expect(retryEntries, hasLength(2));
    retryEntries.sort((a, b) => a.changedAt.compareTo(b.changedAt));
    expect(retryEntries.map((entry) => entry.oldAmount), [10.0, 12.0]);
    expect(retryEntries.map((entry) => entry.newAmount), [12.0, 14.4]);
  });
}
