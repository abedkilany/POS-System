import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 bulk adjusted price and history survive AppStore restart', () async {
    final store = await support.readyPhase5SqliteStore();
    const permissions = {AppPermission.productsCreate, AppPermission.productsEdit};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-bulk-restart-editor',
        fullName: 'Bulk restart editor',
        username: 'm02-w1-bulk-restart-editor',
        passwordHash: '',
        roleId: 'm02-w1-bulk-restart-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Bulk restart editor',
      permissions: permissions,
      rememberLogin: false,
    );
    final product = support.phase5Product(
      id: 'm02-w1-bulk-restart-product',
      code: 'M02-W1-BULK-RESTART',
      name: 'Bulk restart item',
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
    final adjustment = await store.catalog.bulkAdjustProductPrices(
      productIds: [product.id],
      priceListId: 'retail',
      percentage: 20,
      increase: true,
    );
    expect(adjustment.updatedCount, 1);

    await support.shutdownPhase5SqliteStoreForTesting();
    final status = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
    expect(status.sqliteFoundationReady, isTrue);
    await LocalDatabaseService.useSqliteDatabaseForTesting(SqliteMigrationManager.database!);
    await LocalDatabaseService.initialize();
    final restarted = AppStore();
    addTearDown(() async {
      await restarted.runtime.prepareForShutdown();
      restarted.dispose();
    });
    await restarted.runtime.initialize(hydrateHeavyData: false);
    await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);

    final price = restarted.catalog.productPriceFor(product.id, 'retail');
    expect(price, isNotNull);
    expect(price!.baseAmount, 12);
    expect(price.baseCurrencyCode, 'USD');
    final durablePrices = await BusinessSqliteStore.readProductPrices(
      SqliteMigrationManager.database!,
    );
    expect(
      durablePrices.singleWhere((row) => row.productId == product.id && row.priceListId == 'retail').baseAmount,
      12,
    );
    final durableHistory = await BusinessSqliteStore.readProductPriceHistory(
      SqliteMigrationManager.database!,
      productId: product.id,
    );
    final batchEntry = durableHistory.singleWhere((entry) => entry.batchId == adjustment.batchId);
    expect(batchEntry.oldAmount, 10);
    expect(batchEntry.newAmount, 12);
    expect(batchEntry.changeType, 'increase');
  });
}
