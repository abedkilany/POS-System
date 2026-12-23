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

  test('M02-W1 catalog category and unit are persisted and used by a product', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const permissions = {AppPermission.catalogManage};
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-catalog-editor',
        fullName: 'Catalog editor',
        username: 'm02-w1-catalog-editor',
        passwordHash: '',
        roleId: 'm02-w1-catalog-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Catalog editor',
      permissions: permissions,
      rememberLogin: false,
    );
    expect(store.security.hasPermission(AppPermission.catalogManage), isTrue);

    final category = CatalogItem(
      id: 'm02-w1-cat-tools', nameEn: 'Tools', nameAr: 'أدوات', code: 'TOOLS',
    );
    final unit = CatalogItem(
      id: 'm02-w1-unit-pack', nameEn: 'Pack', nameAr: 'عبوة', code: 'PACK',
    );
    await store.catalog.addOrUpdateCategory(category);
    await store.catalog.addOrUpdateUnit(unit);
    final product = support.phase5Product(
      id: 'm02-w1-taxonomy-product',
      code: 'M02-W1-TAX',
      name: 'Tool pack',
      stock: 0,
    ).copyWith(category: category.nameEn, unit: unit.nameEn);
    await store.catalog.addOrUpdateProduct(product);

    // Store collections are the current AppStore view; these reads are from SQLite.
    expect(store.catalog.categories.singleWhere((item) => item.id == category.id).nameEn, 'Tools');
    expect(store.catalog.units.singleWhere((item) => item.id == unit.id).nameEn, 'Pack');
    expect(store.catalog.productById(product.id)?.category, 'Tools');
    expect(store.catalog.productById(product.id)?.unit, 'Pack');

    final durableCategories = await BusinessSqliteStore.readCatalogItems(db, 'catalog_categories');
    final durableUnits = await BusinessSqliteStore.readCatalogItems(db, 'catalog_units');
    final durableProducts = await BusinessSqliteStore.readProducts(db);
    expect(durableCategories.singleWhere((item) => item.id == category.id).nameEn, 'Tools');
    expect(durableUnits.singleWhere((item) => item.id == unit.id).nameEn, 'Pack');
    final persistedProduct = durableProducts.singleWhere((item) => item.id == product.id);
    expect(persistedProduct.category, 'Tools');
    expect(persistedProduct.unit, 'Pack');
  });
}
