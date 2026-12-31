import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W3-PRD-018-N-01 products page displays persisted price history',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'm02-w3-price-history-view';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'M02-W3-PRICE-HISTORY',
        name: 'Price History Product',
        stock: 0,
        price: 12,
      ));
      await store.catalog.setProductBasePriceForList(
        productId: productId,
        priceListId: 'wholesale',
        amount: 8.5,
        currencyCode: 'USD',
      );
      await store.catalog.setProductBasePriceForList(
        productId: productId,
        priceListId: 'wholesale',
        amount: 9.25,
        currencyCode: 'USD',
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
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip('Price history').first);
      await tester.pumpAndSettle();

      expect(find.text('Price history — Price History Product'), findsOneWidget);
      expect(find.textContaining('8.5 → 9.25 USD'), findsOneWidget);
      expect(find.textContaining('Manual change'), findsOneWidget);
    },
  );
}
