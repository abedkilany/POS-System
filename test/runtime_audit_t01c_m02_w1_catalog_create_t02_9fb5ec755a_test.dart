// T02 targeted integration: 46cbafdd33c9b49d7e5959467f04c96afdcc7611
// Original witness: test/runtime_audit_t01c_m02_w1_catalog_create_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/catalog_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 stable category and unit replay keeps one persisted row', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const permissions = {AppPermission.catalogManage, AppPermission.productsCreate};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-taxonomy-creator',
        fullName: 'Taxonomy creator',
        username: 'm02-w1-taxonomy-creator',
        passwordHash: '',
        roleId: 'm02-w1-taxonomy-creator',
        extraPermissions: permissions,
      ),
      currentRole: 'Taxonomy creator',
      permissions: permissions,
      rememberLogin: false,
    );
    expect(store.security.hasPermission(AppPermission.catalogManage), isTrue);
    final category = CatalogItem(
      id: 'm02-w1-create-category', nameEn: 'Tools', nameAr: 'أدوات', code: 'CAT-TOOLS',
    );
    final unit = CatalogItem(
      id: 'm02-w1-create-unit', nameEn: 'Pack', nameAr: 'عبوة', code: 'UNIT-PACK',
    );
    await store.catalog.addOrUpdateCategory(category);
    await store.catalog.addOrUpdateUnit(unit);
    await store.catalog.addOrUpdateCategory(category);
    await store.catalog.addOrUpdateUnit(unit);
    final product = support.phase5Product(
      id: 'm02-w1-create-product', code: 'M02-W1-CREATE', name: 'Tool pack', stock: 0,
    ).copyWith(category: category.code, unit: unit.code);
    await store.catalog.addOrUpdateProduct(product);

    expect(store.catalog.categories.singleWhere((item) => item.id == category.id).code, 'CAT-TOOLS');
    expect(store.catalog.units.singleWhere((item) => item.id == unit.id).code, 'UNIT-PACK');
    expect(store.catalog.productById(product.id)?.category, 'CAT-TOOLS');
    expect(store.catalog.productById(product.id)?.unit, 'UNIT-PACK');
    final durableCategories = await BusinessSqliteStore.readCatalogItems(db, 'catalog_categories');
    final durableUnits = await BusinessSqliteStore.readCatalogItems(db, 'catalog_units');
    final durableProducts = await BusinessSqliteStore.readProducts(db);
    expect(durableCategories.where((item) => item.id == category.id), hasLength(1));
    expect(durableUnits.where((item) => item.id == unit.id), hasLength(1));
    expect(durableCategories.singleWhere((item) => item.id == category.id).code, 'CAT-TOOLS');
    expect(durableUnits.singleWhere((item) => item.id == unit.id).code, 'UNIT-PACK');
    expect(durableCategories.singleWhere((item) => item.id == category.id).nameEn, 'Tools');
    expect(durableUnits.singleWhere((item) => item.id == unit.id).nameEn, 'Pack');
    final durableProduct = durableProducts.singleWhere((item) => item.id == product.id);
    expect(durableProduct.category, 'CAT-TOOLS');
    expect(durableProduct.unit, 'UNIT-PACK');
    final categorySyncOperations = await db.customSelect(
      '''
      SELECT operation FROM sync_events
      WHERE entity_type = 'category' AND entity_id = ?
      ORDER BY sequence, created_at, id
      ''',
      variables: [Variable<String>(category.id)],
    ).get();
    final unitSyncOperations = await db.customSelect(
      '''
      SELECT operation FROM sync_events
      WHERE entity_type = 'unit' AND entity_id = ?
      ORDER BY sequence, created_at, id
      ''',
      variables: [Variable<String>(unit.id)],
    ).get();
    expect(
      categorySyncOperations
          .map((row) => row.read<String>('operation'))
          .toList(),
      <String>['create', 'update'],
    );
    expect(
      unitSyncOperations.map((row) => row.read<String>('operation')).toList(),
      <String>['create', 'update'],
    );
  });
}
