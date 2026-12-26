import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/utils/currency_utils.dart';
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
    'SAL-015.normal quick product selection adds a priced unit to the cart',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w1-sal015-product';
      const productName = 'M01 W1 Cart Add Product';
      const productCode = 'M01-W1-SAL015';
      const price = 12.5;
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: productCode,
          name: productName,
          stock: 6,
          price: price,
          cost: 4,
        ),
      );
      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);

      await tester.tap(find.text(productName).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text('${tr.text('items')}: 1'), findsOneWidget);
      expect(find.text(productName), findsWidgets);
      expect(
        find.textContaining(
          '$productCode • ${formatUsdReferenceAmount(price, store.runtime.profile)} • 1 ',
        ),
        findsOneWidget,
      );
      expect(store.commerce.sales, isEmpty);
    },
  );
}
