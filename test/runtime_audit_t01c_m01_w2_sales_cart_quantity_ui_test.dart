import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-SAL016-NORMAL sale cart quantity action updates the visible line total',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-sale-cart-visible-quantity';
      const productName = 'M01 W2 sale cart visible quantity item';
      const fixtureUnitPrice = 11.0;
      const expectedQuantity = 3;
      const expectedLineTotal = fixtureUnitPrice * expectedQuantity;
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-SALE-CART-VISIBLE-QUANTITY',
          name: productName,
          stock: 8,
          price: fixtureUnitPrice,
          cost: 4,
        ),
      );
      final salesCountBefore =
          (await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS count FROM sales',
      ).getSingle())
              .read<int>('count');
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: SalesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));

      await tester.tap(find.byTooltip(tr.text('search_product')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final result = find.byWidgetPredicate(
        (widget) =>
            widget is ListTile &&
            widget.title is Text &&
            ((widget.title as Text).data ?? '').startsWith('$productName —'),
      );
      expect(result, findsOneWidget);
      await tester.tap(result);
      await tester.pumpAndSettle();
      await tester.tap(result);
      await tester.pumpAndSettle();
      await tester.pageBack();
      await tester.pumpAndSettle();

      expect(find.byTooltip(tr.text('increase_qty')), findsOneWidget);
      await tester.tap(find.byTooltip(tr.text('increase_qty')));
      await tester.pumpAndSettle();

      final quantityField = find.byWidgetPredicate((widget) {
        if (widget is! TextFormField || widget.key is! ValueKey<String>) {
          return false;
        }
        final key = (widget.key as ValueKey<String>).value;
        return key.startsWith('cart_quantity_${productId}_') &&
            key.endsWith('_3');
      });
      expect(quantityField, findsOneWidget);
      expect(
        tester.widget<TextFormField>(quantityField).initialValue,
        expectedQuantity.toString(),
      );
      final catalogProduct = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, name, price FROM products WHERE id = ?',
        variables: const [Variable<String>(productId)],
      ).getSingle();
      expect(catalogProduct.read<String>('id'), productId);
      expect(catalogProduct.read<String>('name'), productName);
      expect((catalogProduct.read<num>('price')).toDouble(), fixtureUnitPrice);
      expect(
        find.text('\$${expectedLineTotal.toStringAsFixed(2)}'),
        findsNWidgets(2),
      );
      expect(store.commerce.sales, isEmpty);
      final salesCountAfter =
          (await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS count FROM sales',
      ).getSingle())
              .read<int>('count');
      expect(salesCountAfter, salesCountBefore);
      final movementCount = await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS count FROM stock_movements WHERE product_id = ?',
        variables: const [Variable<String>(productId)],
      ).getSingle();
      expect(movementCount.read<int>('count'), 0);
    },
  );
}
