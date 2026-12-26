import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _localizedProductsPage(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: ProductsPage(store: store),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W1-PRD-002-CAL-SYNC-01 product editor persists sale-unit ratio and sale consumes it',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w1-prd002-edit-price';
      final product = support.phase5Product(
        id: productId,
        code: 'M02-W1-PRD002',
        name: 'PRD-002 editable price product',
        stock: 6,
        price: 10,
        cost: 4,
      );
      await store.catalog.addOrUpdateProduct(product);
      await store.catalog.setDefaultProductBasePrice(
        productId: productId,
        unitId: 'base',
        amount: 10,
        currencyCode: 'USD',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-prd002-editor',
          fullName: 'PRD-002 editor',
          username: 'm02-w1-prd002-editor',
          passwordHash: '',
          roleId: 'm02-w1-prd002-editor-role',
        ),
        currentRole: 'PRD-002 editor',
        permissions: const <String>{
          AppPermission.productsEdit,
          AppPermission.salesCreate,
        },
        rememberLogin: false,
      );

      await tester.pumpWidget(_localizedProductsPage(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      final productCard = find.ancestor(
        of: find.text(product.name),
        matching: find.byType(Card),
      );
      expect(productCard, findsOneWidget);
      await tester.tap(
        find.descendant(
          of: productCard,
          matching: find.byIcon(Icons.edit_outlined),
        ),
      );
      await tester.pumpAndSettle();
      final retailPrice = find.byWidgetPredicate(
        (widget) => widget is TextFormField &&
            widget.decoration?.labelText == tr.text('retail_price'),
      );
      await tester.ensureVisible(retailPrice);
      await tester.enterText(retailPrice, '12.5');
      await tester.pumpAndSettle();
      final addUnit = find.widgetWithText(
        TextButton,
        tr.text('add_unit'),
      );
      await tester.ensureVisible(addUnit);
      await tester.tap(addUnit);
      await tester.pumpAndSettle();
      final unitName = find.byWidgetPredicate(
        (widget) => widget is TextFormField &&
            widget.decoration?.labelText == tr.text('unit_name'),
      );
      final conversion = find.byWidgetPredicate(
        (widget) => widget is TextFormField &&
            widget.decoration?.labelText == tr.text('conversion_to_base'),
      );
      final unitPrice = find.byWidgetPredicate(
        (widget) => widget is TextFormField &&
            widget.decoration?.labelText == tr.text('unit_sale_price'),
      );
      await tester.ensureVisible(unitName);
      await tester.enterText(unitName, 'Box of three');
      await tester.ensureVisible(conversion);
      await tester.enterText(conversion, '3');
      await tester.ensureVisible(unitPrice);
      await tester.enterText(unitPrice, '36');
      await tester.pumpAndSettle();
      final save = find.widgetWithText(FilledButton, tr.text('save'));
      await tester.ensureVisible(save);
      await tester.tap(save);
      await tester.pumpAndSettle();

      final updated = store.catalog.productById(productId)!;
      expect(updated.originalPrice, 12.5);
      expect(updated.price, 12.5);
      expect(
        store.catalog.productPriceFor(productId, 'retail')?.baseAmount,
        12.5,
      );
      expect(updated.saleUnits, hasLength(1));
      final saleUnit = updated.saleUnits.single;
      expect(saleUnit.name, 'Box of three');
      expect(saleUnit.conversionToBase, 3);
      expect(saleUnit.originalPrice, 36);
      expect(saleUnit.price, 36);
      final db = SqliteMigrationManager.database!;
      final priceRow = await db.customSelect(
        '''SELECT base_amount, base_currency_code
           FROM product_prices
           WHERE product_id = ? AND price_list_id = 'retail' AND unit_id = 'base' ''',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
        ],
      ).getSingle();
      expect(priceRow.read<double>('base_amount'), 12.5);
      expect(priceRow.read<String>('base_currency_code'), 'USD');
      final saleUnitRow = await db.customSelect(
        '''SELECT name, conversion_to_base, price
           FROM product_sale_units WHERE product_id = ?''',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
        ],
      ).getSingle();
      expect(saleUnitRow.read<String>('name'), 'Box of three');
      expect(saleUnitRow.read<double>('conversion_to_base'), 3);
      expect(saleUnitRow.read<double>('price'), 36);
      final saleUnitPrice = await db.customSelect(
        '''SELECT base_amount, base_currency_code
           FROM product_prices WHERE product_id = ? AND unit_id = ?''',
        variables: <Variable<Object>>[
          const Variable<String>(productId),
          Variable<String>(saleUnit.id),
        ],
      ).getSingle();
      expect(saleUnitPrice.read<double>('base_amount'), 36);
      expect(saleUnitPrice.read<String>('base_currency_code'), 'USD');

      final sale = await store.commerce.createSale(
        customerName: 'PRD-002 unit conversion customer',
        paymentMethod: 'Credit',
        paymentStatus: 'credit',
        invoiceCurrency: 'USD',
        paymentCurrency: 'USD',
        items: <SaleItem>[
          SaleItem(
            productId: productId,
            productName: updated.name,
            quantity: 2,
            unitPrice: saleUnit.originalPrice,
            unitName: saleUnit.name,
            conversionToBase: saleUnit.conversionToBase,
          ),
        ],
      );
      expect(sale.total, 72);
      expect(sale.items.single.quantity, 2);
      expect(sale.items.single.conversionToBase, 3);
      expect(sale.items.single.effectiveBaseQuantity, 6);
      final saleLine = await db.customSelect(
        '''SELECT quantity, unit_price, unit_name, base_quantity,
                  conversion_to_base
           FROM sale_items WHERE sale_id = ?''',
        variables: <Variable<Object>>[Variable<String>(sale.id)],
      ).getSingle();
      expect(saleLine.read<double>('quantity'), 2);
      expect(saleLine.read<double>('unit_price'), 36);
      expect(saleLine.read<String>('unit_name'), 'Box of three');
      expect(saleLine.read<double>('base_quantity'), 6);
      expect(saleLine.read<double>('conversion_to_base'), 3);

      final updateEvent = await db.customSelect(
        '''SELECT payload_json
           FROM sync_events
           WHERE entity_type = 'product' AND entity_id = ?
             AND operation = 'update'
           ORDER BY sequence DESC LIMIT 1''',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
        ],
      ).getSingle();
      final payload =
          jsonDecode(updateEvent.read<String>('payload_json'))
              as Map<String, dynamic>;
      expect(payload['id'], productId);
      expect(payload['price'], 12.5);
      expect(payload['originalPrice'], 12.5);

      final durableProduct = await BusinessSqliteStore.readProductById(db, productId);
      expect(durableProduct?.originalPrice, 12.5);
      expect(durableProduct?.price, 12.5);
      expect(durableProduct?.saleUnits.single.conversionToBase, 3);
    },
  );
}
