import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/catalog_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-PRD-005-N-01 category rename persists and updates linked product',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final category = CatalogItem(
        id: 'm02-w3-category-edit',
        nameEn: 'M02 Before Category',
        nameAr: 'قبل',
      );
      const productId = 'm02-w3-category-linked-product';
      await store.catalog.addOrUpdateCategory(category);
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-CATEGORY-EDIT',
        stock: 0,
      ).copyWith(category: category.nameEn));

      await store.catalog.addOrUpdateCategory(
        category.copyWith(
          nameEn: 'M02 Updated Category',
          nameAr: 'بعد',
        ),
      );

      final inMemoryCategory =
          store.catalog.categories.singleWhere((item) => item.id == category.id);
      expect(inMemoryCategory.nameEn, 'M02 Updated Category');
      expect(
        store.catalog.productById(productId)!.category,
        'M02 Updated Category',
      );
      final db = SqliteMigrationManager.database!;
      final categoryRow = await db.customSelect(
        'SELECT id, name_en, name_ar FROM catalog_categories WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(category.id)],
      ).getSingle();
      expect(categoryRow.read<String>('id'), category.id);
      expect(categoryRow.read<String>('name_en'), 'M02 Updated Category');
      expect(categoryRow.read<String>('name_ar'), 'بعد');
      final productRow = await db.customSelect(
        'SELECT id, category FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(productRow.read<String>('id'), productId);
      expect(productRow.read<String>('category'), 'M02 Updated Category');
    },
  );

  test(
    'AUD-T01C-M02-W3-PRD-008-N-01 brand rename persists and updates linked product',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final brand = CatalogItem(
        id: 'm02-w3-brand-edit',
        nameEn: 'M02 Before Brand',
        nameAr: 'قبل',
      );
      const productId = 'm02-w3-brand-linked-product';
      await store.catalog.addOrUpdateBrand(brand);
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-BRAND-EDIT',
        stock: 0,
      ).copyWith(brand: brand.nameEn));

      await store.catalog.addOrUpdateBrand(
        brand.copyWith(nameEn: 'M02 Updated Brand', nameAr: 'بعد'),
      );

      final inMemoryBrand =
          store.catalog.brands.singleWhere((item) => item.id == brand.id);
      expect(inMemoryBrand.nameEn, 'M02 Updated Brand');
      expect(store.catalog.productById(productId)!.brand, 'M02 Updated Brand');
      final db = SqliteMigrationManager.database!;
      final brandRow = await db.customSelect(
        'SELECT id, name_en, name_ar FROM catalog_brands WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(brand.id)],
      ).getSingle();
      expect(brandRow.read<String>('id'), brand.id);
      expect(brandRow.read<String>('name_en'), 'M02 Updated Brand');
      expect(brandRow.read<String>('name_ar'), 'بعد');
      final productRow = await db.customSelect(
        'SELECT id, brand FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(productRow.read<String>('id'), productId);
      expect(productRow.read<String>('brand'), 'M02 Updated Brand');
    },
  );

  test(
    'AUD-T01C-M02-W3-PRD-005-I-01 duplicate category name is rejected without insert',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateCategory(
        CatalogItem(
          id: 'm02-w3-category-duplicate-owner',
          nameEn: 'M02 Duplicate Category',
          nameAr: 'مكرر',
        ),
      );
      final db = SqliteMigrationManager.database!;
      final before = await db.customSelect(
        "SELECT COUNT(*) AS n FROM catalog_categories "
        "WHERE lower(trim(name_en)) = lower(trim(?)) AND deleted_at = ?",
        variables: <Variable<Object>>[
          const Variable<String>('m02 duplicate category'),
          const Variable<String>(''),
        ],
      ).getSingle();

      await expectLater(
        store.catalog.addOrUpdateCategory(
          CatalogItem(
            id: 'm02-w3-category-duplicate-rejected',
            nameEn: ' m02   duplicate category ',
            nameAr: '',
          ),
        ),
        throwsArgumentError,
      );

      expect(
        store.catalog.categories.any(
          (item) => item.id == 'm02-w3-category-duplicate-rejected',
        ),
        isFalse,
      );
      final after = await db.customSelect(
        "SELECT COUNT(*) AS n FROM catalog_categories "
        "WHERE lower(trim(name_en)) = lower(trim(?)) AND deleted_at = ?",
        variables: <Variable<Object>>[
          const Variable<String>('m02 duplicate category'),
          const Variable<String>(''),
        ],
      ).getSingle();
      expect(after.read<int>('n'), before.read<int>('n'));
      final rejectedEventCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'category' "
        "AND entity_id = 'm02-w3-category-duplicate-rejected'",
      ).getSingle();
      expect(rejectedEventCount.read<int>('n'), 0);
      final rejectedCatalogRows = await db.customSelect(
        'SELECT COUNT(*) AS n FROM catalog_categories '
        'WHERE id = ?',
        variables: <Variable<Object>>[
          const Variable<String>('m02-w3-category-duplicate-rejected'),
        ],
      ).getSingle();
      expect(rejectedCatalogRows.read<int>('n'), 0);
    },
  );
}
