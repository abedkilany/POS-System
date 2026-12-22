import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/features/sales/domain/sale_cart.dart';
import 'package:ventio/models/catalog_item.dart';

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

  testWidgets(
  // T01c claim cases: AUD-T01C-W09-018-PRD026-normal (PRD-026.normal), AUD-T01C-W09-018-PRD026-invalid-boundary (PRD-026.invalid_boundary), AUD-T01C-W09-018-PRD026-calculation (PRD-026.calculation), AUD-T01C-W09-018-PRD026-physical-reads-writes (PRD-026.physical_reads_writes), AUD-T01C-W09-018-PRD026-cross-module (PRD-026.cross_module), AUD-T01C-W09-018-PRD027-normal (PRD-027.normal), AUD-T01C-W09-018-PRD027-physical-reads-writes (PRD-027.physical_reads_writes)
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
      expect(tester.takeException(), isNull);
    },
  );
}
