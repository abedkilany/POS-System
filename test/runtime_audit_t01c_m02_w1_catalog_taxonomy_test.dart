import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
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

  test('M02-W1 catalog code edits persist and propagate to product', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const permissions = {
      AppPermission.catalogManage,
      AppPermission.productsCreate,
    };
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
      id: 'm02-w1-cat-tools', nameEn: 'Tools', nameAr: 'أدوات', code: 'CAT-TOOLS',
    );
    final unit = CatalogItem(
      id: 'm02-w1-unit-pack', nameEn: 'Pack', nameAr: 'عبوة', code: 'UNIT-PACK',
    );
    await store.catalog.addOrUpdateCategory(category);
    await store.catalog.addOrUpdateUnit(unit);
    final product = support.phase5Product(
      id: 'm02-w1-taxonomy-product',
      code: 'M02-W1-TAX',
      name: 'Tool pack',
      stock: 0,
    ).copyWith(category: category.code, unit: unit.code);
    await store.catalog.addOrUpdateProduct(product);

    // Store collections are the current AppStore view; these reads are from SQLite.
    expect(store.catalog.categories.singleWhere((item) => item.id == category.id).nameEn, 'Tools');
    expect(store.catalog.units.singleWhere((item) => item.id == unit.id).nameEn, 'Pack');
    expect(store.catalog.productById(product.id)?.category, 'CAT-TOOLS');
    expect(store.catalog.productById(product.id)?.unit, 'UNIT-PACK');

    final durableCategories = await BusinessSqliteStore.readCatalogItems(db, 'catalog_categories');
    final durableUnits = await BusinessSqliteStore.readCatalogItems(db, 'catalog_units');
    final durableProducts = await BusinessSqliteStore.readProducts(db);
    final persistedCategory = durableCategories.singleWhere((item) => item.id == category.id);
    final persistedUnit = durableUnits.singleWhere((item) => item.id == unit.id);
    expect(persistedCategory.nameEn, 'Tools');
    expect(persistedUnit.nameEn, 'Pack');
    final persistedProduct = durableProducts.singleWhere((item) => item.id == product.id);
    expect(persistedProduct.category, 'CAT-TOOLS');
    expect(persistedProduct.unit, 'UNIT-PACK');

    await store.catalog.addOrUpdateCategory(
      persistedCategory.copyWith(nameEn: 'Hand tools', code: 'CAT-HAND'),
    );
    await store.catalog.addOrUpdateUnit(
      persistedUnit.copyWith(nameEn: 'Box', code: 'UNIT-BOX'),
    );
    final updatedProduct = (await BusinessSqliteStore.readProducts(db))
        .singleWhere((item) => item.id == product.id);
    expect(updatedProduct.category, 'CAT-HAND');
    expect(updatedProduct.unit, 'UNIT-BOX');
    final updatedUnit = (await BusinessSqliteStore.readCatalogItems(db, 'catalog_units'))
        .singleWhere((item) => item.id == unit.id);
    expect(updatedUnit.nameEn, 'Box');
    expect(updatedUnit.code, 'UNIT-BOX');
    final updatedCategory = (await BusinessSqliteStore.readCatalogItems(db, 'catalog_categories'))
        .singleWhere((item) => item.id == category.id);
    expect(updatedCategory.code, 'CAT-HAND');

    final productEvents = await db.customSelect(
      '''
      SELECT payload_json FROM sync_events
      WHERE entity_type = 'product' AND entity_id = ? AND operation = 'update'
      ''',
      variables: [Variable<String>(product.id)],
    ).get();
    final references = productEvents.map((row) {
      final payload = jsonDecode(row.read<String>('payload_json'))
          as Map<String, dynamic>;
      return (payload['category'], payload['unit']);
    });
    expect(references, unorderedEquals([
      ('CAT-HAND', 'UNIT-PACK'),
      ('CAT-HAND', 'UNIT-BOX'),
    ]));
    final renamedItems = await db.customSelect(
      "SELECT entity_type, payload_json FROM sync_events "
      "WHERE operation = 'update' AND (entity_id = ? OR entity_id = ?)",
      variables: [Variable<String>(category.id), Variable<String>(unit.id)],
    ).get();
    final itemNames = renamedItems.map((row) {
      final payload = jsonDecode(row.read<String>('payload_json'))
          as Map<String, dynamic>;
      return (row.read<String>('entity_type'), payload['nameEn']);
    });
    expect(itemNames, unorderedEquals([('category', 'Hand tools'), ('unit', 'Box')]));
  });
}
