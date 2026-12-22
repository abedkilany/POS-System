import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/catalog_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _syncEventCount(String entityType, String entityId, String operation) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM sync_events '
    'WHERE entity_type = ? AND entity_id = ? AND operation = ?',
    variables: <Variable<Object>>[
      Variable<String>(entityType),
      Variable<String>(entityId),
      Variable<String>(operation),
    ],
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-W09-001 rejects negative opening stock and preserves the catalog',
      () async {
    final candidate = support.phase5Product(
      id: 'w09-negative-opening',
      code: 'W09-NEGATIVE',
      stock: -0.01,
    );

    await expectLater(
      store.catalog.addOrUpdateProduct(candidate),
      throwsArgumentError,
    );
    expect(store.catalog.productById(candidate.id), isNull);
    final rows = await SqliteMigrationManager.database!.customSelect(
      "SELECT COUNT(*) AS n FROM products WHERE id = 'w09-negative-opening'",
    ).getSingle();
    expect((rows.data['n'] as num).toInt(), 0);
  });

  test('AUD-T01C-W09-002 opening stock is the requested physical quantity',
      () async {
    final product = support.phase5Product(
      id: 'w09-opening-stock',
      code: 'W09-OPENING',
      stock: 3.25,
      cost: 4,
    );
    await store.catalog.addOrUpdateProduct(product);

    final rows = await SqliteMigrationManager.database!.customSelect(
      "SELECT COALESCE(SUM(quantity), 0) AS quantity FROM warehouse_inventory "
      "WHERE product_id = 'w09-opening-stock'",
    ).getSingle();
    expect((rows.data['quantity'] as num).toDouble(), closeTo(3.25, 0.000001));
    expect(store.catalog.productById(product.id)!.stock, closeTo(3.25, 0.000001));
  });

  test('AUD-T01C-W09-015 concurrent product creates retain both distinct IDs',
      () async {
    final first = support.phase5Product(
      id: 'w09-concurrent-product-a',
      code: 'W09-CONCURRENT-A',
      stock: 0,
      price: 8,
    );
    final second = support.phase5Product(
      id: 'w09-concurrent-product-b',
      code: 'W09-CONCURRENT-B',
      stock: 0,
      price: 11,
    );
    await Future.wait(<Future<void>>[
      store.catalog.addOrUpdateProduct(first),
      store.catalog.addOrUpdateProduct(second),
    ]);

    expect(store.catalog.productById(first.id)!.price, 8);
    expect(store.catalog.productById(second.id)!.price, 11);
    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT COUNT(*) AS n FROM products WHERE id IN "
      "('w09-concurrent-product-a', 'w09-concurrent-product-b')",
    ).getSingle();
    expect((row.data['n'] as num).toInt(), 2);
  });

  test('AUD-T01C-W09-003 product edit is denied before changing saved values',
      () async {
    final product = support.phase5Product(
      id: 'w09-permission-product',
      code: 'W09-PERMISSION',
      stock: 0,
      price: 10,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w09-viewer',
        fullName: 'W09 viewer',
        username: 'w09-viewer',
        passwordHash: '',
        roleId: 'w09-no-role',
      ),
      currentRole: 'w09-no-role',
      permissions: <String>{},
      rememberLogin: false,
    );

    await expectLater(
      store.catalog.addOrUpdateProduct(product.copyWith(price: 99)),
      throwsStateError,
    );
    expect(store.catalog.productById(product.id)!.price, 10);
    final rows = await SqliteMigrationManager.database!.customSelect(
      "SELECT price FROM products WHERE id = 'w09-permission-product'",
    ).getSingle();
    expect((rows.data['price'] as num).toDouble(), 10);
  });

  test('AUD-T01C-W09-016 concurrent product edits retain each independent update',
      () async {
    final first = support.phase5Product(
      id: 'w09-concurrent-edit-a',
      code: 'W09-CONCURRENT-EDIT-A',
      stock: 0,
      price: 8,
    );
    final second = support.phase5Product(
      id: 'w09-concurrent-edit-b',
      code: 'W09-CONCURRENT-EDIT-B',
      stock: 0,
      price: 11,
    );
    await store.catalog.addOrUpdateProduct(first);
    await store.catalog.addOrUpdateProduct(second);
    await Future.wait(<Future<void>>[
      store.catalog.addOrUpdateProduct(first.copyWith(price: 13)),
      store.catalog.addOrUpdateProduct(second.copyWith(price: 17)),
    ]);

    final rows = await SqliteMigrationManager.database!.customSelect(
      "SELECT id, price FROM products WHERE id IN "
      "('w09-concurrent-edit-a', 'w09-concurrent-edit-b')",
    ).get();
    expect(rows.length, 2);
    final amountById = <String, double>{
      for (final row in rows)
        row.data['id'] as String: (row.data['price'] as num).toDouble(),
    };
    expect(amountById['w09-concurrent-edit-a'], 13);
    expect(amountById['w09-concurrent-edit-b'], 17);
  });

  test('AUD-T01C-W09-004 product deletion rejects referenced products atomically',
      () async {
    final product = support.phase5Product(
      id: 'w09-referenced-product',
      code: 'W09-REFERENCED',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    final warehouse = await store.inventory.createWarehouse(
      name: 'W09 reference warehouse',
    );
    await store.inventory.adjustStock(
      productId: product.id,
      warehouseId: warehouse.id,
      quantityDelta: 2,
      reason: 'W09 reference fixture',
    );

    await expectLater(store.catalog.deleteProduct(product.id), throwsStateError);
    expect(store.catalog.productById(product.id)!.isDeleted, isFalse);
    final rows = await SqliteMigrationManager.database!.customSelect(
      "SELECT deleted_at FROM products WHERE id = 'w09-referenced-product'",
    ).getSingle();
    expect(rows.data['deleted_at'], '');
  });

  test('AUD-T01C-W09-005 product deletion requires a delete permission',
      () async {
    final product = support.phase5Product(
      id: 'w09-delete-permission',
      code: 'W09-DELETE-PERMISSION',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w09-no-delete',
        fullName: 'W09 no delete',
        username: 'w09-no-delete',
        passwordHash: '',
        roleId: 'w09-no-role',
      ),
      currentRole: 'w09-no-role',
      permissions: <String>{},
      rememberLogin: false,
    );

    await expectLater(store.catalog.deleteProduct(product.id), throwsStateError);
    expect(store.catalog.productById(product.id)!.isDeleted, isFalse);
  });

  test('AUD-T01C-W09-006 catalog create normalizes names and rejects duplicates',
      () async {
    final category = CatalogItem(
      id: 'w09-category',
      nameEn: '  Pantry  ',
      nameAr: '',
    );
    final brand = CatalogItem(
      id: 'w09-brand',
      nameEn: '  Local Mill  ',
      nameAr: '',
    );
    final unit = CatalogItem(
      id: 'w09-unit',
      nameEn: '  Sack  ',
      nameAr: '',
    );
    await store.catalog.addOrUpdateCategory(category);
    await store.catalog.addOrUpdateBrand(brand);
    await store.catalog.addOrUpdateUnit(unit);

    expect(
      store.catalog.categories.singleWhere((item) => item.id == category.id).nameEn,
      '  Pantry  ',
    );
    expect(
      store.catalog.brands.singleWhere((item) => item.id == brand.id).nameEn,
      '  Local Mill  ',
    );
    expect(
      store.catalog.units.singleWhere((item) => item.id == unit.id).nameEn,
      '  Sack  ',
    );
    await expectLater(
      store.catalog.addOrUpdateCategory(
        CatalogItem(id: 'w09-duplicate-category', nameEn: ' pantry ', nameAr: ''),
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.catalog.addOrUpdateBrand(
        CatalogItem(id: 'w09-empty-brand', nameEn: ' ', nameAr: ''),
      ),
      throwsArgumentError,
    );
    await expectLater(
      store.catalog.addOrUpdateUnit(
        CatalogItem(id: 'w09-empty-unit', nameEn: '', nameAr: ' '),
      ),
      throwsArgumentError,
    );
  });

  test('AUD-T01C-W09-007 catalog create persists category brand and unit rows',
      () async {
    await store.catalog.addOrUpdateCategory(
      CatalogItem(id: 'w09-persist-category', nameEn: 'Dry goods', nameAr: ''),
    );
    await store.catalog.addOrUpdateBrand(
      CatalogItem(id: 'w09-persist-brand', nameEn: 'Mill A', nameAr: ''),
    );
    await store.catalog.addOrUpdateUnit(
      CatalogItem(id: 'w09-persist-unit', nameEn: 'Crate', nameAr: ''),
    );

    for (final entry in <(String, String)>[
      ('catalog_categories', 'w09-persist-category'),
      ('catalog_brands', 'w09-persist-brand'),
      ('catalog_units', 'w09-persist-unit'),
    ]) {
      final row = await SqliteMigrationManager.database!.customSelect(
        'SELECT id FROM ${entry.$1} WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(entry.$2)],
      ).getSingle();
      expect(row.data['id'], entry.$2);
    }
    expect(await _syncEventCount('category', 'w09-persist-category', 'create'), 1);
    expect(await _syncEventCount('brand', 'w09-persist-brand', 'create'), 1);
    expect(await _syncEventCount('unit', 'w09-persist-unit', 'create'), 1);
  });

  test('AUD-T01C-W09-010 catalog writes require catalog management permission',
      () async {
    final category =
        CatalogItem(id: 'w09-denied-category', nameEn: 'Denied category', nameAr: '');
    final brand =
        CatalogItem(id: 'w09-denied-brand', nameEn: 'Denied brand', nameAr: '');
    final unit =
        CatalogItem(id: 'w09-denied-unit', nameEn: 'Denied unit', nameAr: '');
    await store.catalog.addOrUpdateCategory(category);
    await store.catalog.addOrUpdateCategory(
      CatalogItem(id: 'w09-denied-category-target', nameEn: 'Target category', nameAr: ''),
    );
    await store.catalog.addOrUpdateBrand(brand);
    await store.catalog.addOrUpdateUnit(unit);
    await store.catalog.addOrUpdateUnit(
      CatalogItem(id: 'w09-denied-unit-target', nameEn: 'Target unit', nameAr: ''),
    );
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w09-catalog-viewer',
        fullName: 'W09 catalog viewer',
        username: 'w09-catalog-viewer',
        passwordHash: '',
        roleId: 'w09-no-catalog-role',
      ),
      currentRole: 'w09-no-catalog-role',
      permissions: <String>{},
      rememberLogin: false,
    );

    await expectLater(
      store.catalog.addOrUpdateCategory(
        CatalogItem(id: 'w09-denied-create-category', nameEn: 'Blocked', nameAr: ''),
      ),
      throwsStateError,
    );
    await expectLater(
      store.catalog.addOrUpdateCategory(category.copyWith(nameEn: 'Blocked category')),
      throwsStateError,
    );
    await expectLater(
      store.catalog.addOrUpdateBrand(brand.copyWith(nameEn: 'Blocked brand')),
      throwsStateError,
    );
    await expectLater(
      store.catalog.addOrUpdateUnit(unit.copyWith(nameEn: 'Blocked unit')),
      throwsStateError,
    );
    await expectLater(
      store.catalog.replaceAndDeleteCatalogItem(
        type: 'category',
        item: category,
        replacement: store.catalog.categories.singleWhere(
          (item) => item.id == 'w09-denied-category-target',
        ),
      ),
      throwsStateError,
    );
    await expectLater(
      store.catalog.replaceAndDeleteCatalogItem(
        type: 'unit',
        item: unit,
        replacement: store.catalog.units.singleWhere(
          (item) => item.id == 'w09-denied-unit-target',
        ),
      ),
      throwsStateError,
    );

    expect(store.catalog.categories.singleWhere((item) => item.id == category.id).isDeleted,
        isFalse);
    expect(store.catalog.brands.singleWhere((item) => item.id == brand.id).nameEn,
        'Denied brand');
    expect(store.catalog.units.singleWhere((item) => item.id == unit.id).isDeleted,
        isFalse);
  });

  test('AUD-T01C-W09-011 concurrent duplicate catalog creates leave one item',
      () async {
    Future<bool> attempt(Future<void> Function() operation) async {
      try {
        await operation();
        return true;
      } on ArgumentError {
        return false;
      }
    }

    final results = await Future.wait(<Future<bool>>[
      attempt(() => store.catalog.addOrUpdateCategory(
            CatalogItem(id: 'w09-race-cat-a', nameEn: 'Race category', nameAr: ''),
          )),
      attempt(() => store.catalog.addOrUpdateCategory(
            CatalogItem(id: 'w09-race-cat-b', nameEn: ' race category ', nameAr: ''),
          )),
      attempt(() => store.catalog.addOrUpdateBrand(
            CatalogItem(id: 'w09-race-brand-a', nameEn: 'Race brand', nameAr: ''),
          )),
      attempt(() => store.catalog.addOrUpdateBrand(
            CatalogItem(id: 'w09-race-brand-b', nameEn: ' race brand ', nameAr: ''),
          )),
      attempt(() => store.catalog.addOrUpdateUnit(
            CatalogItem(id: 'w09-race-unit-a', nameEn: 'Race unit', nameAr: ''),
          )),
      attempt(() => store.catalog.addOrUpdateUnit(
            CatalogItem(id: 'w09-race-unit-b', nameEn: ' race unit ', nameAr: ''),
          )),
    ]);

    expect(results.where((accepted) => accepted).length, 3);
    expect(
      store.catalog.categories.where(
        (item) => item.nameEn.trim().toLowerCase() == 'race category',
      ).length,
      1,
    );
    expect(
      store.catalog.brands.where(
        (item) => item.nameEn.trim().toLowerCase() == 'race brand',
      ).length,
      1,
    );
    expect(
      store.catalog.units.where(
        (item) => item.nameEn.trim().toLowerCase() == 'race unit',
      ).length,
      1,
    );
  });

  test('AUD-T01C-W09-012 repeating product edits keeps one durable product row',
      () async {
    final product = support.phase5Product(
      id: 'w09-repeat-edit',
      code: 'W09-REPEAT-EDIT',
      stock: 0,
      price: 12,
    );
    await store.catalog.addOrUpdateProduct(product);
    final edit = product.copyWith(name: 'Renamed once', price: 15);
    await store.catalog.addOrUpdateProduct(edit);
    await store.catalog.addOrUpdateProduct(edit);

    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT COUNT(*) AS n, name, price FROM products WHERE id = 'w09-repeat-edit'",
    ).getSingle();
    expect((row.data['n'] as num).toInt(), 1);
    expect(row.data['name'], 'Renamed once');
    expect((row.data['price'] as num).toDouble(), 15);
  });

  test('AUD-T01C-W09-013 repeated product deletion remains a single tombstone',
      () async {
    final product = support.phase5Product(
      id: 'w09-repeat-delete',
      code: 'W09-REPEAT-DELETE',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.deleteProduct(product.id);
    await store.catalog.deleteProduct(product.id);

    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT COUNT(*) AS n, deleted_at FROM products WHERE id = 'w09-repeat-delete'",
    ).getSingle();
    expect((row.data['n'] as num).toInt(), 1);
    expect(row.data['deleted_at'], isNotEmpty);
  });

  test('AUD-T01C-W09-014 replaying catalog rename preserves linked values',
      () async {
    final category =
        CatalogItem(id: 'w09-replay-category', nameEn: 'Before', nameAr: '');
    final brand =
        CatalogItem(id: 'w09-replay-brand', nameEn: 'Before brand', nameAr: '');
    final unit =
        CatalogItem(id: 'w09-replay-unit', nameEn: 'Before unit', nameAr: '');
    await store.catalog.addOrUpdateCategory(category);
    await store.catalog.addOrUpdateBrand(brand);
    await store.catalog.addOrUpdateUnit(unit);
    final product = support
        .phase5Product(
          id: 'w09-replay-product',
          code: 'W09-REPLAY',
          stock: 0,
        )
        .copyWith(
          category: category.nameEn,
          brand: brand.nameEn,
          unit: unit.nameEn,
        );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.addOrUpdateCategory(category.copyWith(nameEn: 'After'));
    await store.catalog.addOrUpdateCategory(category.copyWith(nameEn: 'After'));
    await store.catalog.addOrUpdateBrand(brand.copyWith(nameEn: 'After brand'));
    await store.catalog.addOrUpdateBrand(brand.copyWith(nameEn: 'After brand'));
    await store.catalog.addOrUpdateUnit(unit.copyWith(nameEn: 'After unit'));
    await store.catalog.addOrUpdateUnit(unit.copyWith(nameEn: 'After unit'));

    final saved = store.catalog.productById(product.id)!;
    expect(saved.category, 'After');
    expect(saved.brand, 'After brand');
    expect(saved.unit, 'After unit');
    final rows = await SqliteMigrationManager.database!.customSelect(
      "SELECT COUNT(*) AS n FROM products WHERE id = 'w09-replay-product'",
    ).getSingle();
    expect((rows.data['n'] as num).toInt(), 1);
  });

  test('AUD-T01C-W09-019 catalog changes survive AppStore recreation', () async {
    final oldCategory =
        CatalogItem(id: 'w09-restart-old-category', nameEn: 'Restart old', nameAr: '');
    final nextCategory = CatalogItem(
      id: 'w09-restart-new-category',
      nameEn: 'Restart next',
      nameAr: '',
    );
    final oldUnit =
        CatalogItem(id: 'w09-restart-old-unit', nameEn: 'Restart unit old', nameAr: '');
    final nextUnit = CatalogItem(
      id: 'w09-restart-new-unit',
      nameEn: 'Restart unit next',
      nameAr: '',
    );
    final brand =
        CatalogItem(id: 'w09-restart-brand', nameEn: 'Restart brand', nameAr: '');
    await store.catalog.addOrUpdateCategory(oldCategory);
    await store.catalog.addOrUpdateCategory(nextCategory);
    await store.catalog.addOrUpdateUnit(oldUnit);
    await store.catalog.addOrUpdateUnit(nextUnit);
    await store.catalog.addOrUpdateBrand(brand);
    final product = support
        .phase5Product(
          id: 'w09-restart-product',
          code: 'W09-RESTART',
          stock: 0,
        )
        .copyWith(
          category: oldCategory.nameEn,
          unit: oldUnit.nameEn,
          brand: brand.nameEn,
        );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.replaceAndDeleteCatalogItem(
      type: 'category',
      item: oldCategory,
      replacement: nextCategory,
    );
    await store.catalog.replaceAndDeleteCatalogItem(
      type: 'unit',
      item: oldUnit,
      replacement: nextUnit,
    );
    await store.catalog.addOrUpdateBrand(brand.copyWith(nameEn: 'Restart brand updated'));

    await store.runtime.prepareForShutdown();
    final restarted = AppStore();
    try {
      await restarted.runtime.initialize();
      await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);

      final saved = restarted.catalog.productById(product.id)!;
      expect(saved.category, nextCategory.nameEn);
      expect(saved.unit, nextUnit.nameEn);
      expect(saved.brand, 'Restart brand updated');
      expect(
        restarted.catalog.categories.singleWhere((item) => item.id == oldCategory.id).isDeleted,
        isTrue,
      );
      expect(
        restarted.catalog.units.singleWhere((item) => item.id == oldUnit.id).isDeleted,
        isTrue,
      );
    } finally {
      restarted.dispose();
    }
  });

  test('AUD-T01C-W09-008 catalog rename propagates by type and persists',
      () async {
    final category =
        CatalogItem(id: 'w09-rename-category', nameEn: 'Beans', nameAr: '');
    final brand =
        CatalogItem(id: 'w09-rename-brand', nameEn: 'Mill B', nameAr: '');
    final unit = CatalogItem(id: 'w09-rename-unit', nameEn: 'Bag', nameAr: '');
    await store.catalog.addOrUpdateCategory(category);
    await store.catalog.addOrUpdateBrand(brand);
    await store.catalog.addOrUpdateUnit(unit);
    final product = support
        .phase5Product(
          id: 'w09-rename-linked-product',
          code: 'W09-RENAME-LINKED',
          stock: 0,
        )
        .copyWith(
          category: category.nameEn,
          brand: brand.nameEn,
          unit: unit.nameEn,
        );
    await store.catalog.addOrUpdateProduct(product);

    await store.catalog.addOrUpdateCategory(
        category.copyWith(nameEn: 'Pulses'));
    await store.catalog.addOrUpdateBrand(brand.copyWith(nameEn: 'Mill C'));
    await store.catalog.addOrUpdateUnit(unit.copyWith(nameEn: 'Carton'));

    final saved = store.catalog.productById(product.id)!;
    expect(saved.category, 'Pulses');
    expect(saved.brand, 'Mill C');
    expect(saved.unit, 'Carton');
    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT name_en FROM catalog_categories WHERE id = 'w09-rename-category'",
    ).getSingle();
    expect(row.data['name_en'], 'Pulses');
    final brandRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT name_en FROM catalog_brands WHERE id = 'w09-rename-brand'",
    ).getSingle();
    final unitRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT name_en FROM catalog_units WHERE id = 'w09-rename-unit'",
    ).getSingle();
    expect(brandRow.data['name_en'], 'Mill C');
    expect(unitRow.data['name_en'], 'Carton');
    expect(await _syncEventCount('category', category.id, 'update'), 1);
    expect(await _syncEventCount('brand', brand.id, 'update'), 1);
    expect(await _syncEventCount('unit', unit.id, 'update'), 1);
  });

  test('AUD-T01C-W09-009 replacing a used category and unit updates product refs',
      () async {
    final oldCategory =
        CatalogItem(id: 'w09-old-category', nameEn: 'Old category', nameAr: '');
    final newCategory = CatalogItem(
        id: 'w09-new-category', nameEn: 'New category', nameAr: '');
    final oldUnit =
        CatalogItem(id: 'w09-old-unit', nameEn: 'Old unit', nameAr: '');
    final newUnit =
        CatalogItem(id: 'w09-new-unit', nameEn: 'New unit', nameAr: '');
    await store.catalog.addOrUpdateCategory(oldCategory);
    await store.catalog.addOrUpdateCategory(newCategory);
    await store.catalog.addOrUpdateUnit(oldUnit);
    await store.catalog.addOrUpdateUnit(newUnit);
    final product = support
        .phase5Product(
          id: 'w09-replace-product',
          code: 'W09-REPLACE',
          stock: 0,
        )
        .copyWith(category: oldCategory.nameEn, unit: oldUnit.nameEn);
    await store.catalog.addOrUpdateProduct(product);

    await expectLater(
      store.catalog.replaceAndDeleteCatalogItem(
        type: 'category',
        item: oldCategory,
      ),
      throwsStateError,
    );
    expect(store.catalog.productById(product.id)!.category, oldCategory.nameEn);
    await store.catalog.replaceAndDeleteCatalogItem(
      type: 'category',
      item: oldCategory,
      replacement: newCategory,
    );
    await store.catalog.replaceAndDeleteCatalogItem(
      type: 'unit',
      item: oldUnit,
      replacement: newUnit,
    );

    final saved = store.catalog.productById(product.id)!;
    expect(saved.category, newCategory.nameEn);
    expect(saved.unit, newUnit.nameEn);
    expect(store.catalog.categories.singleWhere((item) => item.id == oldCategory.id).isDeleted,
        isTrue);
    expect(store.catalog.units.singleWhere((item) => item.id == oldUnit.id).isDeleted,
        isTrue);
    final categoryRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT deleted_at FROM catalog_categories WHERE id = 'w09-old-category'",
    ).getSingle();
    final unitRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT deleted_at FROM catalog_units WHERE id = 'w09-old-unit'",
    ).getSingle();
    final productRow = await SqliteMigrationManager.database!.customSelect(
      "SELECT category, unit FROM products WHERE id = 'w09-replace-product'",
    ).getSingle();
    expect(categoryRow.data['deleted_at'], isNotEmpty);
    expect(unitRow.data['deleted_at'], isNotEmpty);
    expect(productRow.data['category'], newCategory.nameEn);
    expect(productRow.data['unit'], newUnit.nameEn);
    expect(await _syncEventCount('category', oldCategory.id, 'delete'), 1);
    expect(await _syncEventCount('unit', oldUnit.id, 'delete'), 1);
    expect(await _syncEventCount('product', product.id, 'update'), 2);
  });
}
