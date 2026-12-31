// T02 targeted integration: a349e6036aca5ab434daad6e46d0f2db4e66c5b3
// Original witness: test/runtime_audit_t01c_m02_w1_product_edit_price_sync_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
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
    'AUD-T01C-M02-W1-PRD-002-CAL-SYNC-01 product editor price reaches price row and product event',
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
        stock: 0,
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
        permissions: const <String>{AppPermission.productsEdit},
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
    },
  );
}
