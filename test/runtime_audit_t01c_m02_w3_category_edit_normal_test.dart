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
}
