import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _salesApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'SAL-004.normal SalesPage confirmation clears the active cart',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productName = 'M01 W1 Clear Cart Product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-sal004-clear-cart-product',
          code: 'M01-W1-SAL004-CLEAR',
          name: productName,
          stock: 4,
          price: 12,
          cost: 5,
        ),
      );
      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final itemCount = () => find.text('${tr.text('items')}: 1');
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);

      await tester.tap(find.text(productName).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(itemCount(), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, tr.text('clear_cart')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('confirm_clear_cart')), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('clear')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      expect(itemCount(), findsNothing);
      expect(store.commerce.sales, isEmpty);
    },
  );
}
