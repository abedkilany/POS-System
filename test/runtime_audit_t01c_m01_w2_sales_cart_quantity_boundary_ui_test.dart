import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/product.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-SAL016-BOUNDARY zero sale quantity is clamped to one in the cart',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-sale-cart-zero-quantity-boundary';
      const productName = 'M01 W2 sale cart zero boundary item';
      final product = support.phase5Product(
        id: productId,
        code: 'M01-W2-SALE-CART-ZERO-BOUNDARY',
        name: productName,
        stock: 8,
        price: 11,
        cost: 4,
      );
      expect(product.allowsDecimalQuantity, isFalse);
      await store.catalog.addOrUpdateProduct(product);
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
      await tester.pageBack();
      await tester.pumpAndSettle();

      final quantityField = find.byWidgetPredicate((widget) {
        if (widget is! TextFormField || widget.key is! ValueKey<String>) {
          return false;
        }
        final key = (widget.key as ValueKey<String>).value;
        return key.startsWith('cart_quantity_${productId}_') &&
            key.endsWith('_1');
      });
      expect(quantityField, findsOneWidget);
      await tester.tap(quantityField);
      await tester.enterText(quantityField, '0');
      await tester.testTextInput.receiveAction(TextInputAction.done);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(tr.text('increase_qty')));
      await tester.pumpAndSettle();
      final quantityAfterIncrement = find.byWidgetPredicate((widget) {
        if (widget is! TextFormField || widget.key is! ValueKey<String>) {
          return false;
        }
        final key = (widget.key as ValueKey<String>).value;
        return key.startsWith('cart_quantity_${productId}_') &&
            key.endsWith('_2');
      });
      expect(quantityAfterIncrement, findsOneWidget);
      expect(
        tester.widget<TextFormField>(quantityAfterIncrement).initialValue,
        '2',
      );
      expect(find.text(r'$22.00'), findsNWidgets(2));

      expect(store.commerce.sales, isEmpty);
      final movementCount = await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS count FROM stock_movements WHERE product_id = ?',
        variables: const [Variable<String>(productId)],
      ).getSingle();
      expect(movementCount.read<int>('count'), 0);
    },
  );
}
