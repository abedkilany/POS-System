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

  test('M02-W1 replacing a used category changes product code before delete', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const permissions = {
      AppPermission.catalogManage,
      AppPermission.productsCreate,
    };
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'm02-w1-category-editor',
        fullName: 'Category editor',
        username: 'm02-w1-category-editor',
        passwordHash: '',
        roleId: 'm02-w1-category-editor',
        extraPermissions: permissions,
      ),
      currentRole: 'Category editor',
      permissions: permissions,
      rememberLogin: false,
    );
    expect(store.security.hasPermission(AppPermission.catalogManage), isTrue);

    final oldCategory = CatalogItem(
      id: 'm02-w1-category-old',
      nameEn: 'Legacy tools',
      nameAr: 'أدوات قديمة',
      code: 'CAT-OLD',
    );
    final replacement = CatalogItem(
      id: 'm02-w1-category-new',
      nameEn: 'Current tools',
      nameAr: 'أدوات حالية',
      code: 'CAT-CURRENT',
    );
    await store.catalog.addOrUpdateCategory(oldCategory);
    await store.catalog.addOrUpdateCategory(replacement);
    final product = support.phase5Product(
      id: 'm02-w1-category-product',
      code: 'M02-W1-CAT-PRODUCT',
      name: 'Workshop set',
      stock: 0,
    ).copyWith(category: oldCategory.code);
    await store.catalog.addOrUpdateProduct(product);
    expect(store.catalog.productsUsingCatalogItem('category', oldCategory), 1);

    await store.catalog.replaceAndDeleteCatalogItem(
      type: 'category', item: oldCategory, replacement: replacement,
    );

    // The live catalog and product cache are distinct from the database reads below.
    expect(store.catalog.productById(product.id)?.category, replacement.code);
    expect(store.catalog.categories.any((item) => item.id == oldCategory.id), isFalse);
    final persistedCategories = await BusinessSqliteStore.readCatalogItems(db, 'catalog_categories');
    final persistedProducts = await BusinessSqliteStore.readProducts(db);
    expect(persistedCategories.singleWhere((item) => item.id == oldCategory.id).isDeleted, isTrue);
    expect(persistedProducts.singleWhere((item) => item.id == product.id).category, replacement.code);

    Future<List<QueryRow>> readEvents() => db.customSelect(
      '''
      SELECT entity_type, entity_id, operation, payload_json
      FROM sync_events
      WHERE (entity_type = 'category' AND entity_id = ? AND operation = 'delete')
         OR (entity_type = 'product' AND entity_id = ? AND operation = 'update')
      ORDER BY entity_type
      ''',
      variables: [Variable<String>(oldCategory.id), Variable<String>(product.id)],
    ).get();
    final events = await readEvents();
    expect(events, hasLength(2));
    final deletedCategory = events.singleWhere((row) => row.read<String>('entity_type') == 'category');
    expect(deletedCategory.read<String>('entity_id'), oldCategory.id);
    final productEvent = events.singleWhere((row) => row.read<String>('entity_type') == 'product');
    expect(productEvent.read<String>('entity_id'), product.id);
    final productPayload = jsonDecode(productEvent.read<String>('payload_json')) as Map<String, dynamic>;
    expect(productPayload['category'], replacement.code);

    await store.catalog.replaceAndDeleteCatalogItem(
      type: 'category', item: oldCategory, replacement: replacement,
    );
    final replayEvents = await readEvents();
    expect(replayEvents.map((row) => row.data), events.map((row) => row.data));
    final replayCategory = (await BusinessSqliteStore.readCatalogItems(db, 'catalog_categories'))
        .singleWhere((item) => item.id == oldCategory.id);
    expect(replayCategory.deletedAt,
        persistedCategories.singleWhere((item) => item.id == oldCategory.id).deletedAt);
  });
}
