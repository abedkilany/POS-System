import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W3-PRD-001-X-02 product editor saves edits and SalesPage renders its quick product',
    (tester) async {
      tester.view.physicalSize = const Size(1200, 900);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-product-quick-add-ui';
      const productName = 'M02 W3 Quick Add';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M02-W3-QUICK-ADD',
          name: productName,
          stock: 0,
        ).copyWith(
          barcode: 'M02-W3-QUICK-ADD-BARCODE',
          unit: 'piece',
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        Supplier(
          id: 'm02-w3-supplier',
          name: 'M02 W3 Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: ProductsPage(store: store),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      await tester.tap(find.byTooltip(tr.text('edit')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      // AUD-T01C-M02-W3-PRD-002-N-01
      const editedProductName = 'M02 W3 Edited Quick Add';
      final nameField = find.byType(TextFormField).at(1);
      await tester.ensureVisible(nameField);
      await tester.enterText(nameField, editedProductName);

      // AUD-T01C-M02-W3-PRD-002-X-01
      final pricingTitle = find.text(tr.text('pricing')).last;
      await tester.ensureVisible(pricingTitle);
      await tester.tap(pricingTitle);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final retailPriceField = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration.labelText == tr.text('retail_price'),
      );
      await tester.ensureVisible(retailPriceField);
      await tester.enterText(retailPriceField, '12');
      final supplierPricesTitle = find.text(tr.text('supplier_prices')).last;
      await tester.ensureVisible(supplierPricesTitle);
      await tester.tap(supplierPricesTitle);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final addSupplierPrice = find.widgetWithText(
        FilledButton,
        tr.text('add'),
      );
      await tester.ensureVisible(addSupplierPrice);
      await tester.tap(addSupplierPrice);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final supplierDialogFields = find.descendant(
        of: find.byType(AlertDialog).last,
        matching: find.byType(TextFormField),
      );
      final supplierCost = supplierDialogFields.first;
      await tester.enterText(supplierCost, '2.75');
      final supplierSku = supplierDialogFields.at(1);
      await tester.enterText(supplierSku, 'M02-W3-SUPPLIER-SKU');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final addToQuickProducts = find.widgetWithText(
        SwitchListTile,
        tr.text('add_to_quick_products'),
      );
      expect(addToQuickProducts, findsOneWidget);
      await tester.ensureVisible(addToQuickProducts);
      await tester.tap(addToQuickProducts);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final save = find.text(tr.text('save')).last;
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final db = SqliteMigrationManager.database!;
      final productRow = await db.customSelect(
        'SELECT id, name, barcode FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      expect(productRow.read<String>('id'), productId);
      expect(productRow.read<String>('name'), editedProductName);
      expect(productRow.read<String>('barcode'), 'M02-W3-QUICK-ADD-BARCODE');
      final retailPriceRows = await db.customSelect(
        'SELECT price_list_id, base_amount FROM product_prices '
        'WHERE product_id = ? AND price_list_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>('retail'),
        ],
      ).get();
      expect(retailPriceRows, hasLength(1));
      expect(retailPriceRows.single.read<double>('base_amount'), 12);

      final supplierPriceRows = await db.customSelect(
        'SELECT product_id, supplier_id, cost, currency, supplier_sku '
        'FROM supplier_product_prices WHERE product_id = ? AND supplier_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
          Variable<String>('m02-w3-supplier'),
        ],
      ).get();
      expect(supplierPriceRows, hasLength(1));
      expect(supplierPriceRows.single.read<String>('product_id'), productId);
      expect(
        supplierPriceRows.single.read<String>('supplier_id'),
        'm02-w3-supplier',
      );
      expect(supplierPriceRows.single.read<double>('cost'), 2.75);
      expect(
        supplierPriceRows.single.read<String>('supplier_sku'),
        'M02-W3-SUPPLIER-SKU',
      );

      const storageKey = 'sale_quick_product_pages_v1';
      final settingRows = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(storageKey)],
      ).get();
      expect(settingRows, hasLength(1));
      final pages = jsonDecode(settingRows.single.read<String>('value')) as List;
      final page = pages.single as Map;
      final slots = page['slots'] as List;
      final matchingSlots = slots.whereType<Map>().where(
        (slot) => slot['productId'] == productId,
      );
      expect(matchingSlots, hasLength(1));
      expect(matchingSlots.single['shortName'], editedProductName);

      final mirrorRows = await db.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(storageKey)],
      ).get();
      expect(mirrorRows, hasLength(1));
      expect(jsonDecode(mirrorRows.single.read<String>('value')), pages);

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: SalesPage(store: store),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(editedProductName), findsOneWidget);
    },
  );
}
