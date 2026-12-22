import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/catalog_item.dart';
import 'package:ventio/models/product.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _failInsertFor(String table, String id) async {
  await SqliteMigrationManager.database!.customStatement('''
    CREATE TRIGGER w09_injected_write_failure
    BEFORE INSERT ON $table
    WHEN NEW.id = '$id'
    BEGIN
      SELECT RAISE(ABORT, 'W09 injected SQLite persistence failure');
    END;
  ''');
}

Future<void> _failSaleUnitDeleteFor(String productId) async {
  await SqliteMigrationManager.database!.customStatement('''
    CREATE TRIGGER w09_injected_sale_unit_delete_failure
    BEFORE DELETE ON product_sale_units
    WHEN OLD.product_id = '$productId'
    BEGIN
      SELECT RAISE(ABORT, 'W09 injected SQLite sale-unit failure');
    END;
  ''');
}

Future<void> _expectInjectedFailure(Future<void> Function() operation) async {
  try {
    await expectLater(operation(), throwsA(anything));
  } finally {
    await SqliteMigrationManager.database!.customStatement(
      'DROP TRIGGER IF EXISTS w09_injected_write_failure',
    );
    await SqliteMigrationManager.database!.customStatement(
      'DROP TRIGGER IF EXISTS w09_injected_sale_unit_delete_failure',
    );
  }
}

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // T01c claim cases: AUD-T01C-W09-028-PRD002-failure-atomicity (PRD-002.failure_atomicity)
  test('AUD-T01C-W09-028 product edit SQLite failure preserves stored values',
      () async {
    final product = support.phase5Product(
      id: 'w09-fail-edit-product',
      code: 'W09-FAIL-EDIT',
      stock: 0,
      price: 10,
    );
    await store.catalog.addOrUpdateProduct(product);
    await _failInsertFor('products', product.id);

    await _expectInjectedFailure(
      () => store.catalog.addOrUpdateProduct(product.copyWith(price: 19)),
    );
    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT price FROM products WHERE id = 'w09-fail-edit-product'",
    ).getSingle();
    expect((row.data['price'] as num).toDouble(), 10);
  });

  // T01c claim cases: AUD-T01C-W09-029-PRD003-failure-atomicity (PRD-003.failure_atomicity)
  test('AUD-T01C-W09-029 product delete SQLite failure preserves active row',
      () async {
    final product = support.phase5Product(
      id: 'w09-fail-delete-product',
      code: 'W09-FAIL-DELETE',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    await _failInsertFor('products', product.id);

    await _expectInjectedFailure(() => store.catalog.deleteProduct(product.id));
    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT deleted_at FROM products WHERE id = 'w09-fail-delete-product'",
    ).getSingle();
    expect(row.data['deleted_at'], '');
  });

  // T01c claim cases: AUD-T01C-W09-030-PRD004-failure-atomicity (PRD-004.failure_atomicity)
  test('AUD-T01C-W09-030 category create SQLite failure leaves no row',
      () async {
    const id = 'w09-fail-create-category';
    await _failInsertFor('catalog_categories', id);
    await _expectInjectedFailure(
      () => store.catalog.addOrUpdateCategory(
        CatalogItem(id: id, nameEn: 'Failure category', nameAr: ''),
      ),
    );
    final row = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM catalog_categories WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(id)],
    ).getSingle();
    expect((row.data['n'] as num).toInt(), 0);
  });

  // T01c claim cases: AUD-T01C-W09-031-PRD005-failure-atomicity (PRD-005.failure_atomicity)
  test('AUD-T01C-W09-031 category edit SQLite failure preserves prior name',
      () async {
    final category =
        CatalogItem(id: 'w09-fail-edit-category', nameEn: 'Before', nameAr: '');
    await store.catalog.addOrUpdateCategory(category);
    await _failInsertFor('catalog_categories', category.id);
    await _expectInjectedFailure(
      () => store.catalog.addOrUpdateCategory(category.copyWith(nameEn: 'After')),
    );
    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT name_en FROM catalog_categories WHERE id = 'w09-fail-edit-category'",
    ).getSingle();
    expect(row.data['name_en'], 'Before');
  });

  // T01c claim cases: AUD-T01C-W09-032-PRD006-failure-atomicity (PRD-006.failure_atomicity), AUD-T01C-W09-032-PRD009-failure-atomicity (PRD-009.failure_atomicity)
  test('AUD-T01C-W09-032 category replacement SQLite failure changes no rows',
      () async {
    final old = CatalogItem(
      id: 'w09-fail-replace-category-old',
      nameEn: 'Old failure category',
      nameAr: '',
    );
    final replacement = CatalogItem(
      id: 'w09-fail-replace-category-new',
      nameEn: 'New failure category',
      nameAr: '',
    );
    await store.catalog.addOrUpdateCategory(old);
    await store.catalog.addOrUpdateCategory(replacement);
    final product = support
        .phase5Product(
          id: 'w09-fail-replace-category-product',
          code: 'W09-FAIL-REPLACE-CAT',
          stock: 0,
        )
        .copyWith(category: old.nameEn);
    await store.catalog.addOrUpdateProduct(product);
    await _failInsertFor('catalog_categories', old.id);

    await _expectInjectedFailure(
      () => store.catalog.replaceAndDeleteCatalogItem(
        type: 'category',
        item: old,
        replacement: replacement,
      ),
    );
    final productRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT category FROM products WHERE id = 'w09-fail-replace-category-product'",
    ).getSingle();
    final categoryRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT deleted_at FROM catalog_categories "
      "WHERE id = 'w09-fail-replace-category-old'",
    ).getSingle();
    expect(productRow.data['category'], old.nameEn);
    expect(categoryRow.data['deleted_at'], '');
  });

  // T01c claim cases: AUD-T01C-W09-033-PRD007-failure-atomicity (PRD-007.failure_atomicity)
  test('AUD-T01C-W09-033 brand create SQLite failure leaves no row', () async {
    const id = 'w09-fail-create-brand';
    await _failInsertFor('catalog_brands', id);
    await _expectInjectedFailure(
      () => store.catalog.addOrUpdateBrand(
        CatalogItem(id: id, nameEn: 'Failure brand', nameAr: ''),
      ),
    );
    final row = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM catalog_brands WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(id)],
    ).getSingle();
    expect((row.data['n'] as num).toInt(), 0);
  });

  // T01c claim cases: AUD-T01C-W09-034-PRD008-failure-atomicity (PRD-008.failure_atomicity)
  test('AUD-T01C-W09-034 brand edit SQLite failure preserves prior name',
      () async {
    final brand =
        CatalogItem(id: 'w09-fail-edit-brand', nameEn: 'Before brand', nameAr: '');
    await store.catalog.addOrUpdateBrand(brand);
    await _failInsertFor('catalog_brands', brand.id);
    await _expectInjectedFailure(
      () => store.catalog.addOrUpdateBrand(brand.copyWith(nameEn: 'After brand')),
    );
    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT name_en FROM catalog_brands WHERE id = 'w09-fail-edit-brand'",
    ).getSingle();
    expect(row.data['name_en'], 'Before brand');
  });

  // T01c claim cases: AUD-T01C-W09-035-PRD010-failure-atomicity (PRD-010.failure_atomicity)
  test('AUD-T01C-W09-035 unit create SQLite failure leaves no row', () async {
    const id = 'w09-fail-create-unit';
    await _failInsertFor('catalog_units', id);
    await _expectInjectedFailure(
      () => store.catalog.addOrUpdateUnit(
        CatalogItem(id: id, nameEn: 'Failure unit', nameAr: ''),
      ),
    );
    final row = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM catalog_units WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(id)],
    ).getSingle();
    expect((row.data['n'] as num).toInt(), 0);
  });

  // T01c claim cases: AUD-T01C-W09-036-PRD011-failure-atomicity (PRD-011.failure_atomicity)
  test('AUD-T01C-W09-036 unit edit SQLite failure preserves prior name',
      () async {
    final unit =
        CatalogItem(id: 'w09-fail-edit-unit', nameEn: 'Before unit', nameAr: '');
    await store.catalog.addOrUpdateUnit(unit);
    await _failInsertFor('catalog_units', unit.id);
    await _expectInjectedFailure(
      () => store.catalog.addOrUpdateUnit(unit.copyWith(nameEn: 'After unit')),
    );
    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT name_en FROM catalog_units WHERE id = 'w09-fail-edit-unit'",
    ).getSingle();
    expect(row.data['name_en'], 'Before unit');
  });

  // T01c claim cases: AUD-T01C-W09-037-PRD009-failure-atomicity (PRD-009.failure_atomicity), AUD-T01C-W09-037-PRD012-failure-atomicity (PRD-012.failure_atomicity)
  test('AUD-T01C-W09-037 unit replacement SQLite failure changes no rows',
      () async {
    final old =
        CatalogItem(id: 'w09-fail-replace-unit-old', nameEn: 'Old unit', nameAr: '');
    final replacement = CatalogItem(
      id: 'w09-fail-replace-unit-new',
      nameEn: 'Replacement unit',
      nameAr: '',
    );
    await store.catalog.addOrUpdateUnit(old);
    await store.catalog.addOrUpdateUnit(replacement);
    final product = support
        .phase5Product(
          id: 'w09-fail-replace-unit-product',
          code: 'W09-FAIL-REPLACE-UNIT',
          stock: 0,
        )
        .copyWith(unit: old.nameEn);
    await store.catalog.addOrUpdateProduct(product);
    await _failInsertFor('catalog_units', old.id);

    await _expectInjectedFailure(
      () => store.catalog.replaceAndDeleteCatalogItem(
        type: 'unit',
        item: old,
        replacement: replacement,
      ),
    );
    final productRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT unit FROM products WHERE id = 'w09-fail-replace-unit-product'",
    ).getSingle();
    final unitRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT deleted_at FROM catalog_units WHERE id = 'w09-fail-replace-unit-old'",
    ).getSingle();
    expect(productRow.data['unit'], old.nameEn);
    expect(unitRow.data['deleted_at'], '');
  });

  // T01c claim cases: AUD-T01C-W09-038-PRD027-failure-atomicity (PRD-027.failure_atomicity)
  test('AUD-T01C-W09-038 sale-unit removal SQLite failure preserves row',
      () async {
    const productId = 'w09-fail-sale-unit-removal';
    final product = support
        .phase5Product(
          id: productId,
          code: 'W09-FAIL-SALE-UNIT',
          stock: 0,
        )
        .copyWith(
          saleUnits: const <ProductSaleUnit>[
            ProductSaleUnit(
              id: 'w09-fail-sale-unit',
              name: 'Failure case',
              conversionToBase: 4,
              price: 20,
            ),
          ],
        );
    await store.catalog.addOrUpdateProduct(product);
    await _failSaleUnitDeleteFor(productId);

    await _expectInjectedFailure(
      () => store.catalog.addOrUpdateProduct(
        product.copyWith(saleUnits: const <ProductSaleUnit>[]),
      ),
    );
    final row = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM product_sale_units WHERE product_id = ?',
      variables: <Variable<Object>>[Variable<String>(productId)],
    ).getSingle();
    expect((row.data['n'] as num).toInt(), 1);
  });
}
