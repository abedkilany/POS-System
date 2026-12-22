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

  // T01c claim cases: AUD-T01C-W09-001-PRD001-invalid-boundary (PRD-001.invalid_boundary)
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

  // T01c claim cases: AUD-T01C-W09-002-PRD001-calculation (PRD-001.calculation)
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

  // T01c claim cases: AUD-T01C-W09-015-PRD001-concurrency (PRD-001.concurrency)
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

  // T01c claim cases: AUD-T01C-W09-003-PRD002-permissions (PRD-002.permissions)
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

  // T01c claim cases: AUD-T01C-W09-016-PRD002-concurrency (PRD-002.concurrency)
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

  // T01c claim cases: AUD-T01C-W09-004-PRD003-invalid-boundary (PRD-003.invalid_boundary), AUD-T01C-W09-004-PRD003-physical-reads-writes (PRD-003.physical_reads_writes)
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

  // T01c claim cases: AUD-T01C-W09-005-PRD003-permissions (PRD-003.permissions)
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

  // T01c claim cases: AUD-T01C-W09-006-PRD004-invalid-boundary (PRD-004.invalid_boundary), AUD-T01C-W09-006-PRD007-invalid-boundary (PRD-007.invalid_boundary), AUD-T01C-W09-006-PRD010-invalid-boundary (PRD-010.invalid_boundary)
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

  // T01c claim cases: AUD-T01C-W09-007-PRD004-sync (PRD-004.sync), AUD-T01C-W09-007-PRD007-physical-reads-writes (PRD-007.physical_reads_writes), AUD-T01C-W09-007-PRD007-sync (PRD-007.sync), AUD-T01C-W09-007-PRD010-physical-reads-writes (PRD-010.physical_reads_writes), AUD-T01C-W09-007-PRD010-sync (PRD-010.sync)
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

  // T01c claim cases: AUD-T01C-W09-010-PRD004-permissions (PRD-004.permissions), AUD-T01C-W09-010-PRD005-permissions (PRD-005.permissions), AUD-T01C-W09-010-PRD006-permissions (PRD-006.permissions), AUD-T01C-W09-010-PRD007-permissions (PRD-007.permissions), AUD-T01C-W09-010-PRD008-permissions (PRD-008.permissions), AUD-T01C-W09-010-PRD009-permissions (PRD-009.permissions), AUD-T01C-W09-010-PRD010-permissions (PRD-010.permissions), AUD-T01C-W09-010-PRD011-permissions (PRD-011.permissions), AUD-T01C-W09-010-PRD012-permissions (PRD-012.permissions)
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

  // T01c claim cases: AUD-T01C-W09-011-PRD004-concurrency (PRD-004.concurrency), AUD-T01C-W09-011-PRD007-concurrency (PRD-007.concurrency), AUD-T01C-W09-011-PRD010-concurrency (PRD-010.concurrency)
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

  // T01c claim cases: AUD-T01C-W09-012-PRD002-retry-idempotency (PRD-002.retry_idempotency)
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

  // T01c claim cases: AUD-T01C-W09-013-PRD003-retry-idempotency (PRD-003.retry_idempotency)
  // T01c claim cases: AUD-T01C-W09-013-PRD003-retry-idempotency (PRD-003.retry_idempotency), AUD-T01C-W09-013-PRD003-concurrency (PRD-003.concurrency)
  test('AUD-T01C-W09-013 repeated product deletion remains a single tombstone',
      () async {
    final product = support.phase5Product(
      id: 'w09-repeat-delete',
      code: 'W09-REPEAT-DELETE',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    await Future.wait(<Future<void>>[
      store.catalog.deleteProduct(product.id),
      store.catalog.deleteProduct(product.id),
    ]);

    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT COUNT(*) AS n, deleted_at FROM products WHERE id = 'w09-repeat-delete'",
    ).getSingle();
    expect((row.data['n'] as num).toInt(), 1);
    expect(row.data['deleted_at'], isNotEmpty);
  });

  // T01c claim cases: AUD-T01C-W09-014-PRD005-retry-idempotency (PRD-005.retry_idempotency), AUD-T01C-W09-014-PRD008-retry-idempotency (PRD-008.retry_idempotency), AUD-T01C-W09-014-PRD011-retry-idempotency (PRD-011.retry_idempotency)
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

  // T01c claim cases: AUD-T01C-W09-019-PRD004-restart (PRD-004.restart), AUD-T01C-W09-019-PRD005-restart (PRD-005.restart), AUD-T01C-W09-019-PRD006-restart (PRD-006.restart), AUD-T01C-W09-019-PRD007-restart (PRD-007.restart), AUD-T01C-W09-019-PRD008-restart (PRD-008.restart), AUD-T01C-W09-019-PRD009-restart (PRD-009.restart), AUD-T01C-W09-019-PRD010-restart (PRD-010.restart), AUD-T01C-W09-019-PRD011-restart (PRD-011.restart), AUD-T01C-W09-019-PRD012-restart (PRD-012.restart)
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

  // T01c claim cases: AUD-T01C-W09-020-PRD002-restart (PRD-002.restart), AUD-T01C-W09-020-PRD003-restart (PRD-003.restart)
  test('AUD-T01C-W09-020 product edit and deletion survive AppStore recreation',
      () async {
    final edited = support.phase5Product(
      id: 'w09-restart-edited-product',
      code: 'W09-RESTART-EDITED',
      stock: 0,
      price: 9,
    );
    final deleted = support.phase5Product(
      id: 'w09-restart-deleted-product',
      code: 'W09-RESTART-DELETED',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(edited);
    await store.catalog.addOrUpdateProduct(deleted);
    await store.catalog.addOrUpdateProduct(edited.copyWith(price: 21));
    await store.catalog.deleteProduct(deleted.id);
    await store.runtime.prepareForShutdown();

    final restarted = AppStore();
    try {
      await restarted.runtime.initialize();
      await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);

      expect(restarted.catalog.productById(edited.id)!.price, 21);
      expect(restarted.catalog.productById(deleted.id)!.isDeleted, isTrue);
      final rows = await SqliteMigrationManager.database!.customSelect(
        "SELECT id, deleted_at FROM products WHERE id IN "
        "('w09-restart-edited-product', 'w09-restart-deleted-product')",
      ).get();
      expect(rows, hasLength(2));
      final deletedRow = rows.singleWhere(
        (row) => row.data['id'] == deleted.id,
      );
      expect(deletedRow.data['deleted_at'], isNotEmpty);
    } finally {
      restarted.dispose();
    }
  });

  // T01c claim cases: AUD-T01C-W09-027-PRD003-reversal (PRD-003.reversal)
  test('AUD-T01C-W09-027 restoring a deleted product clears its tombstone',
      () async {
    final product = support.phase5Product(
      id: 'w09-restored-product',
      code: 'W09-RESTORED',
      stock: 0,
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.deleteProduct(product.id);
    expect(store.catalog.productById(product.id)!.isDeleted, isTrue);

    await store.catalog.addOrUpdateProduct(
      store.catalog.productById(product.id)!.copyWith(clearDeletedAt: true),
    );

    expect(store.catalog.productById(product.id)!.isDeleted, isFalse);
    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT COUNT(*) AS n, deleted_at FROM products WHERE id = 'w09-restored-product'",
    ).getSingle();
    expect((row.data['n'] as num).toInt(), 1);
    expect(row.data['deleted_at'], '');
  });

  // T01c claim cases: AUD-T01C-W09-021-PRD005-concurrency (PRD-005.concurrency), AUD-T01C-W09-021-PRD008-concurrency (PRD-008.concurrency), AUD-T01C-W09-021-PRD011-concurrency (PRD-011.concurrency)
  test('AUD-T01C-W09-021 concurrent catalog renames retain distinct values',
      () async {
    final categoryA =
        CatalogItem(id: 'w09-race-edit-category-a', nameEn: 'Category A', nameAr: '');
    final categoryB =
        CatalogItem(id: 'w09-race-edit-category-b', nameEn: 'Category B', nameAr: '');
    final brandA =
        CatalogItem(id: 'w09-race-edit-brand-a', nameEn: 'Brand A', nameAr: '');
    final brandB =
        CatalogItem(id: 'w09-race-edit-brand-b', nameEn: 'Brand B', nameAr: '');
    final unitA =
        CatalogItem(id: 'w09-race-edit-unit-a', nameEn: 'Unit A', nameAr: '');
    final unitB =
        CatalogItem(id: 'w09-race-edit-unit-b', nameEn: 'Unit B', nameAr: '');
    await store.catalog.addOrUpdateCategory(categoryA);
    await store.catalog.addOrUpdateCategory(categoryB);
    await store.catalog.addOrUpdateBrand(brandA);
    await store.catalog.addOrUpdateBrand(brandB);
    await store.catalog.addOrUpdateUnit(unitA);
    await store.catalog.addOrUpdateUnit(unitB);

    await Future.wait(<Future<void>>[
      store.catalog.addOrUpdateCategory(categoryA.copyWith(nameEn: 'Category A updated')),
      store.catalog.addOrUpdateCategory(categoryB.copyWith(nameEn: 'Category B updated')),
      store.catalog.addOrUpdateBrand(brandA.copyWith(nameEn: 'Brand A updated')),
      store.catalog.addOrUpdateBrand(brandB.copyWith(nameEn: 'Brand B updated')),
      store.catalog.addOrUpdateUnit(unitA.copyWith(nameEn: 'Unit A updated')),
      store.catalog.addOrUpdateUnit(unitB.copyWith(nameEn: 'Unit B updated')),
    ]);

    for (final pair in <(List<CatalogItem>, String, String)>[
      (store.catalog.categories, categoryA.id, 'Category A updated'),
      (store.catalog.categories, categoryB.id, 'Category B updated'),
      (store.catalog.brands, brandA.id, 'Brand A updated'),
      (store.catalog.brands, brandB.id, 'Brand B updated'),
      (store.catalog.units, unitA.id, 'Unit A updated'),
      (store.catalog.units, unitB.id, 'Unit B updated'),
    ]) {
      expect(pair.$1.singleWhere((item) => item.id == pair.$2).nameEn, pair.$3);
    }
  });

  // T01c claim cases: AUD-T01C-W09-022-PRD006-concurrency (PRD-006.concurrency), AUD-T01C-W09-022-PRD012-concurrency (PRD-012.concurrency), AUD-T01C-W09-022-PRD012-retry-idempotency (PRD-012.retry_idempotency)
  test('AUD-T01C-W09-022 concurrent catalog deletions leave a live item',
      () async {
    final categories = <CatalogItem>[
      CatalogItem(id: 'w09-delete-cat-a', nameEn: 'Delete category A', nameAr: ''),
      CatalogItem(id: 'w09-delete-cat-b', nameEn: 'Delete category B', nameAr: ''),
      CatalogItem(id: 'w09-delete-cat-keep', nameEn: 'Keep category', nameAr: ''),
    ];
    final units = <CatalogItem>[
      CatalogItem(id: 'w09-delete-unit-a', nameEn: 'Delete unit A', nameAr: ''),
      CatalogItem(id: 'w09-delete-unit-b', nameEn: 'Delete unit B', nameAr: ''),
      CatalogItem(id: 'w09-delete-unit-keep', nameEn: 'Keep unit', nameAr: ''),
    ];
    for (final item in categories) {
      await store.catalog.addOrUpdateCategory(item);
    }
    for (final item in units) {
      await store.catalog.addOrUpdateUnit(item);
    }

    await Future.wait(<Future<void>>[
      store.catalog.replaceAndDeleteCatalogItem(type: 'category', item: categories[0]),
      store.catalog.replaceAndDeleteCatalogItem(type: 'category', item: categories[1]),
      store.catalog.replaceAndDeleteCatalogItem(type: 'unit', item: units[0]),
      store.catalog.replaceAndDeleteCatalogItem(type: 'unit', item: units[1]),
    ]);
    await store.catalog.replaceAndDeleteCatalogItem(
      type: 'category',
      item: categories[0],
    );
    await store.catalog.replaceAndDeleteCatalogItem(
      type: 'unit',
      item: units[0],
    );

    expect(store.catalog.categories.singleWhere((item) => item.id == categories[0].id).isDeleted,
        isTrue);
    expect(store.catalog.categories.singleWhere((item) => item.id == categories[1].id).isDeleted,
        isTrue);
    expect(store.catalog.categories.singleWhere((item) => item.id == categories[2].id).isDeleted,
        isFalse);
    expect(store.catalog.units.singleWhere((item) => item.id == units[0].id).isDeleted,
        isTrue);
    expect(store.catalog.units.singleWhere((item) => item.id == units[1].id).isDeleted,
        isTrue);
    expect(store.catalog.units.singleWhere((item) => item.id == units[2].id).isDeleted,
        isFalse);
  });

  // T01c claim cases: AUD-T01C-W09-024-PRD011-invalid-boundary (PRD-011.invalid_boundary)
  test('AUD-T01C-W09-024 invalid unit rename does not change the saved unit',
      () async {
    final unit =
        CatalogItem(id: 'w09-invalid-unit-edit', nameEn: 'Stable unit', nameAr: '');
    await store.catalog.addOrUpdateUnit(unit);

    await expectLater(
      store.catalog.addOrUpdateUnit(
        unit.copyWith(nameEn: ' ', nameAr: '\t'),
      ),
      throwsArgumentError,
    );
    expect(
      store.catalog.units.singleWhere((item) => item.id == unit.id).nameEn,
      'Stable unit',
    );
    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT name_en FROM catalog_units WHERE id = 'w09-invalid-unit-edit'",
    ).getSingle();
    expect(row.data['name_en'], 'Stable unit');
  });

  // T01c claim cases: AUD-T01C-W09-008-PRD005-physical-reads-writes (PRD-005.physical_reads_writes), AUD-T01C-W09-008-PRD005-sync (PRD-005.sync), AUD-T01C-W09-008-PRD008-physical-reads-writes (PRD-008.physical_reads_writes), AUD-T01C-W09-008-PRD008-sync (PRD-008.sync), AUD-T01C-W09-008-PRD011-physical-reads-writes (PRD-011.physical_reads_writes), AUD-T01C-W09-008-PRD011-sync (PRD-011.sync)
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

  // T01c claim cases: AUD-T01C-W09-009-PRD006-invalid-boundary (PRD-006.invalid_boundary), AUD-T01C-W09-009-PRD006-physical-reads-writes (PRD-006.physical_reads_writes), AUD-T01C-W09-009-PRD006-sync (PRD-006.sync), AUD-T01C-W09-009-PRD009-normal (PRD-009.normal), AUD-T01C-W09-009-PRD009-physical-reads-writes (PRD-009.physical_reads_writes), AUD-T01C-W09-009-PRD009-sync (PRD-009.sync), AUD-T01C-W09-009-PRD012-physical-reads-writes (PRD-012.physical_reads_writes), AUD-T01C-W09-009-PRD012-sync (PRD-012.sync)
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
