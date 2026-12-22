import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/features/sales/domain/sale_cart.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/catalog_item.dart';
import 'package:ventio/models/product.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapProducts(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: ProductsPage(store: store),
    );

Future<int> _syncCount(String entityId, String operation) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    "SELECT COUNT(*) AS n FROM sync_events "
    "WHERE entity_type = 'product' AND entity_id = ? AND operation = ?",
    variables: <Variable<Object>>[
      Variable<String>(entityId),
      Variable<String>(operation),
    ],
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('AUD-T01C-W09-017 brand replace/delete rejection preserves the brand',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final brand = CatalogItem(
      id: 'w09-unsupported-brand-delete',
      nameEn: 'Brand that stays',
      nameAr: '',
    );
    await store.catalog.addOrUpdateBrand(brand);

    await expectLater(
      store.catalog.replaceAndDeleteCatalogItem(type: 'brand', item: brand),
      throwsArgumentError,
    );
    expect(store.catalog.brands.singleWhere((item) => item.id == brand.id).isDeleted,
        isFalse);
    final row = await SqliteMigrationManager.database!.customSelect(
      "SELECT deleted_at FROM catalog_brands WHERE id = 'w09-unsupported-brand-delete'",
    ).getSingle();
    expect(row.data['deleted_at'], '');
  });

  // T01c claim cases: AUD-T01C-W09-023-PRD026-retry-idempotency (PRD-026.retry_idempotency), AUD-T01C-W09-023-PRD026-restart (PRD-026.restart), AUD-T01C-W09-023-PRD026-sync (PRD-026.sync), AUD-T01C-W09-023-PRD027-retry-idempotency (PRD-027.retry_idempotency), AUD-T01C-W09-023-PRD027-restart (PRD-027.restart), AUD-T01C-W09-023-PRD027-sync (PRD-027.sync)
  test('AUD-T01C-W09-023 sale-unit replay and removal survive store recreation',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final unit = ProductSaleUnit(
      id: 'w09-replay-box',
      name: 'Box',
      conversionToBase: 8,
      price: 72,
      originalPrice: 72,
    );
    final product = support
        .phase5Product(
          id: 'w09-replay-sale-unit-product',
          code: 'W09-REPLAY-UNIT',
          stock: 0,
        )
        .copyWith(saleUnits: <ProductSaleUnit>[unit]);
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.setDefaultProductBasePrice(
      productId: product.id,
      unitId: unit.id,
      amount: 72,
      currencyCode: 'USD',
    );
    await store.catalog.addOrUpdateProduct(product);
    await store.catalog.setDefaultProductBasePrice(
      productId: product.id,
      unitId: unit.id,
      amount: 72,
      currencyCode: 'USD',
    );
    final initialRows = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM product_sale_units WHERE product_id = ?',
      variables: <Variable<Object>>[Variable<String>(product.id)],
    ).getSingle();
    final priceRows = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM product_prices WHERE product_id = ? AND unit_id = ?',
      variables: <Variable<Object>>[
        Variable<String>(product.id),
        Variable<String>(unit.id),
      ],
    ).getSingle();
    expect((initialRows.data['n'] as num).toInt(), 1);
    expect((priceRows.data['n'] as num).toInt(), 1);
    expect(await _syncCount(product.id, 'create'), 1);

    await store.runtime.prepareForShutdown();
    final restartedWithUnit = AppStore();
    try {
      await restartedWithUnit.runtime.initialize();
      await restartedWithUnit.runtime.ensureHeavyDataLoaded(failOnError: true);
      expect(
        restartedWithUnit.catalog.productById(product.id)!.saleUnits.single.id,
        unit.id,
      );
      expect(
        restartedWithUnit.catalog.defaultProductPriceFor(
          product.id,
          unitId: unit.id,
        )!.baseAmount,
        72,
      );

      final withoutUnit = product.copyWith(saleUnits: const <ProductSaleUnit>[]);
      await restartedWithUnit.catalog.addOrUpdateProduct(withoutUnit);
      await restartedWithUnit.catalog.addOrUpdateProduct(withoutUnit);
      await restartedWithUnit.runtime.prepareForShutdown();
      final restartedWithoutUnit = AppStore();
      try {
        await restartedWithoutUnit.runtime.initialize();
        await restartedWithoutUnit.runtime.ensureHeavyDataLoaded(failOnError: true);
        expect(restartedWithoutUnit.catalog.productById(product.id)!.saleUnits,
            isEmpty);
        final removed = await SqliteMigrationManager.database!.customSelect(
          'SELECT COUNT(*) AS n FROM product_sale_units WHERE product_id = ?',
          variables: <Variable<Object>>[Variable<String>(product.id)],
        ).getSingle();
        expect((removed.data['n'] as num).toInt(), 0);
        expect(await _syncCount(product.id, 'update'), greaterThanOrEqualTo(2));
      } finally {
        restartedWithoutUnit.dispose();
      }
    } finally {
      restartedWithUnit.dispose();
    }
  });

  // T01c claim cases: AUD-T01C-W09-018-PRD026-normal (PRD-026.normal), AUD-T01C-W09-018-PRD026-invalid-boundary (PRD-026.invalid_boundary), AUD-T01C-W09-018-PRD026-calculation (PRD-026.calculation), AUD-T01C-W09-018-PRD026-physical-reads-writes (PRD-026.physical_reads_writes), AUD-T01C-W09-018-PRD026-cross-module (PRD-026.cross_module), AUD-T01C-W09-018-PRD027-normal (PRD-027.normal), AUD-T01C-W09-018-PRD027-physical-reads-writes (PRD-027.physical_reads_writes), AUD-T01C-W09-018-PRD027-cross-module (PRD-027.cross_module), AUD-T01C-W09-018-PRD026-failure-atomicity (PRD-026.failure_atomicity), AUD-T01C-W09-018-PRD026-sync (PRD-026.sync), AUD-T01C-W09-018-PRD027-sync (PRD-027.sync)
  testWidgets(
    'AUD-T01C-W09-018 sale-unit create validates conversion and saves its price',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();

      await tester.pumpWidget(_wrapProducts(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('add_product')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final productName = find.byWidgetPredicate(
        (widget) => widget is TextFormField &&
            widget.decoration?.labelText == '${tr.text('product_name')} *',
      );
      await tester.enterText(productName, 'W09 Sale Unit Product');

      final saleUnitsLabel = find.text(tr.text('sale_units'));
      await tester.ensureVisible(saleUnitsLabel);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(TextButton, tr.text('add_unit')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      Finder unitField(String label) => find.byWidgetPredicate(
            (widget) => widget is TextFormField &&
                widget.decoration?.labelText == label,
          );

      await tester.enterText(unitField(tr.text('unit_name')), 'Case of six');
      await tester.enterText(unitField(tr.text('conversion_to_base')), '0');
      await tester.enterText(unitField(tr.text('unit_sale_price')), '48');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('invalid_number')), findsOneWidget);
      expect(
        store.catalog.products.where((item) => item.name == 'W09 Sale Unit Product'),
        isEmpty,
      );
      final failedSave = await SqliteMigrationManager.database!.customSelect(
        "SELECT COUNT(*) AS n FROM products WHERE name = 'W09 Sale Unit Product'",
      ).getSingle();
      expect((failedSave.data['n'] as num).toInt(), 0);

      await tester.enterText(unitField(tr.text('conversion_to_base')), '6');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final product = store.catalog.products.singleWhere(
        (item) => item.name == 'W09 Sale Unit Product',
      );
      expect(product.saleUnits, hasLength(1));
      final saleUnit = product.saleUnits.single;
      expect(saleUnit.name, 'Case of six');
      expect(saleUnit.conversionToBase, 6);
      expect(saleUnit.originalPrice, 48);
      final cart = SaleCart()..add(product, saleUnit);
      cart.changeQuantity(0, 2);
      expect(cart.items.single.baseQuantity, 12);
      expect(cart.subtotal, 96);
      expect(
        store.catalog.defaultProductPriceFor(product.id, unitId: saleUnit.id)!
            .baseAmount,
        48,
      );
      final priceRow = await SqliteMigrationManager.database!.customSelect(
        'SELECT base_amount FROM product_prices WHERE product_id = ? AND unit_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(product.id),
          Variable<String>(saleUnit.id),
        ],
      ).getSingle();
      expect((priceRow.data['base_amount'] as num).toDouble(), 48);
      expect(await _syncCount(product.id, 'create'), 1);

      final replayEdit = find.byTooltip(tr.text('edit')).first;
      await tester.tap(replayEdit);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.ensureVisible(find.text(tr.text('sale_units')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final replayRows = await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS n FROM product_sale_units WHERE product_id = ?',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      expect((replayRows.data['n'] as num).toInt(), 1);

      final editButton = find.byTooltip(tr.text('edit')).first;
      await tester.tap(editButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.ensureVisible(find.text(tr.text('sale_units')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byIcon(Icons.delete_outline).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('no_extra_sale_units')), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(
        store.catalog.productById(product.id)!.saleUnits,
        isEmpty,
      );
      final removed = await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS n FROM product_sale_units WHERE product_id = ?',
        variables: <Variable<Object>>[Variable<String>(product.id)],
      ).getSingle();
      expect((removed.data['n'] as num).toInt(), 0);
      expect(
        store.catalog.productById(product.id)!.effectiveSaleUnits
            .map((item) => item.id),
        isNot(contains(saleUnit.id)),
      );
      expect(await _syncCount(product.id, 'update'), greaterThanOrEqualTo(2));
      expect(tester.takeException(), isNull);
    },
  );

  // T01c claim cases: AUD-T01C-W09-025-PRD026-permissions (PRD-026.permissions), AUD-T01C-W09-025-PRD027-permissions (PRD-027.permissions)
  test('AUD-T01C-W09-025 product permission protects sale-unit edits', () async {
    final store = await support.readyPhase5SqliteStore();
    final unit = ProductSaleUnit(
      id: 'w09-protected-case',
      name: 'Case',
      conversionToBase: 4,
      price: 28,
      originalPrice: 28,
    );
    final product = support
        .phase5Product(
          id: 'w09-protected-sale-unit',
          code: 'W09-PROTECTED-UNIT',
          stock: 0,
        )
        .copyWith(saleUnits: <ProductSaleUnit>[unit]);
    await store.catalog.addOrUpdateProduct(product);
    await store.security.applySessionUser(
      activeUser: const AppUser(
        id: 'w09-sale-unit-viewer',
        fullName: 'W09 sale unit viewer',
        username: 'w09-sale-unit-viewer',
        passwordHash: '',
        roleId: 'w09-no-product-role',
      ),
      currentRole: 'w09-no-product-role',
      permissions: <String>{},
      rememberLogin: false,
    );

    await expectLater(
      store.catalog.addOrUpdateProduct(
        product.copyWith(saleUnits: const <ProductSaleUnit>[]),
      ),
      throwsStateError,
    );
    expect(store.catalog.productById(product.id)!.saleUnits, hasLength(1));
    final rows = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM product_sale_units WHERE product_id = ?',
      variables: <Variable<Object>>[Variable<String>(product.id)],
    ).getSingle();
    expect((rows.data['n'] as num).toInt(), 1);
  });

  // T01c claim cases: AUD-T01C-W09-026-PRD026-concurrency (PRD-026.concurrency), AUD-T01C-W09-026-PRD027-concurrency (PRD-027.concurrency)
  test('AUD-T01C-W09-026 concurrent sale-unit adds and removals stay isolated',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final firstUnit = ProductSaleUnit(
      id: 'w09-race-unit-a',
      name: 'Case A',
      conversionToBase: 4,
      price: 24,
      originalPrice: 24,
    );
    final secondUnit = ProductSaleUnit(
      id: 'w09-race-unit-b',
      name: 'Case B',
      conversionToBase: 6,
      price: 42,
      originalPrice: 42,
    );
    final first = support
        .phase5Product(id: 'w09-race-unit-product-a', code: 'W09-RACE-UNIT-A', stock: 0)
        .copyWith(saleUnits: <ProductSaleUnit>[firstUnit]);
    final second = support
        .phase5Product(id: 'w09-race-unit-product-b', code: 'W09-RACE-UNIT-B', stock: 0)
        .copyWith(saleUnits: <ProductSaleUnit>[secondUnit]);
    await Future.wait(<Future<void>>[
      store.catalog.addOrUpdateProduct(first),
      store.catalog.addOrUpdateProduct(second),
    ]);
    await Future.wait(<Future<void>>[
      store.catalog.setDefaultProductBasePrice(
        productId: first.id,
        unitId: firstUnit.id,
        amount: 24,
        currencyCode: 'USD',
      ),
      store.catalog.setDefaultProductBasePrice(
        productId: second.id,
        unitId: secondUnit.id,
        amount: 42,
        currencyCode: 'USD',
      ),
    ]);
    expect(store.catalog.productById(first.id)!.saleUnits.single.id, firstUnit.id);
    expect(store.catalog.productById(second.id)!.saleUnits.single.id, secondUnit.id);

    await Future.wait(<Future<void>>[
      store.catalog.addOrUpdateProduct(
        first.copyWith(saleUnits: const <ProductSaleUnit>[]),
      ),
      store.catalog.addOrUpdateProduct(
        second.copyWith(saleUnits: const <ProductSaleUnit>[]),
      ),
    ]);
    final rows = await SqliteMigrationManager.database!.customSelect(
      'SELECT product_id, COUNT(*) AS n FROM product_sale_units '
      'WHERE product_id IN (?, ?) GROUP BY product_id',
      variables: <Variable<Object>>[
        Variable<String>(first.id),
        Variable<String>(second.id),
      ],
    ).get();
    expect(rows, isEmpty);
    expect(store.catalog.productById(first.id)!.saleUnits, isEmpty);
    expect(store.catalog.productById(second.id)!.saleUnits, isEmpty);
  });

  // T01c claim cases: AUD-T01C-W09-039-PRD027-invalid-boundary (PRD-027.invalid_boundary)
  testWidgets(
    'AUD-T01C-W09-039 absent sale unit has no removable form action',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1200);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'w09-no-sale-unit',
        code: 'W09-NO-SALE-UNIT',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(product);
      await tester.pumpWidget(_wrapProducts(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      await tester.tap(find.byTooltip(tr.text('edit')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.ensureVisible(find.text(tr.text('sale_units')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text(tr.text('no_extra_sale_units')), findsOneWidget);
      final dialog = find.byType(AlertDialog).last;
      expect(
        find.descendant(of: dialog, matching: find.byIcon(Icons.delete_outline)),
        findsNothing,
      );
      expect(store.catalog.productById(product.id)!.saleUnits, isEmpty);
    },
  );
}
