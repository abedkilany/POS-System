import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/catalog_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 edited unit reference survives fresh AppStore and SQLite reopen', () async {
    final store = await support.readyPhase5SqliteStore();
    const permissions = {AppPermission.catalogManage, AppPermission.productsCreate};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-restart-editor', fullName: 'Restart editor',
        username: 'm02-w1-restart-editor', passwordHash: '',
        roleId: 'm02-w1-restart-editor', extraPermissions: permissions,
      ),
      currentRole: 'Restart editor', permissions: permissions, rememberLogin: false,
    );
    final category = CatalogItem(
      id: 'm02-w1-restart-category', nameEn: 'Tools', nameAr: '', code: 'CAT-TOOLS',
    );
    final oldUnit = CatalogItem(
      id: 'm02-w1-restart-unit', nameEn: 'Pack', nameAr: '', code: 'UNIT-PACK',
    );
    await store.catalog.addOrUpdateCategory(category);
    await store.catalog.addOrUpdateUnit(oldUnit);
    final product = support.phase5Product(
      id: 'm02-w1-restart-product', code: 'M02-W1-RESTART', name: 'Tool pack', stock: 0,
    ).copyWith(category: category.code, unit: oldUnit.code);
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.addOrUpdateUnit(oldUnit.copyWith(code: 'UNIT-BOX', nameEn: 'Box'));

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

    expect(restarted.catalog.units.singleWhere((item) => item.id == oldUnit.id).code, 'UNIT-BOX');
    expect(restarted.catalog.productById(product.id)?.unit, 'UNIT-BOX');
    final durableUnits = await BusinessSqliteStore.readCatalogItems(
      SqliteMigrationManager.database!, 'catalog_units',
    );
    final durableProducts = await BusinessSqliteStore.readProducts(SqliteMigrationManager.database!);
    expect(durableUnits.singleWhere((item) => item.id == oldUnit.id).code, 'UNIT-BOX');
    expect(durableProducts.singleWhere((item) => item.id == product.id).unit, 'UNIT-BOX');
  });
}
