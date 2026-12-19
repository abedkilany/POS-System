import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'sale price selector applies retail and wholesale tiers to the current cart',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'audit-price-list',
          code: 'AUD-LIST',
          name: 'Price List Probe',
          stock: 10,
          price: 12,
          cost: 4,
        ),
      );
      for (final price in <(String, double)>[
        ('retail', 12),
        ('wholesale', 9),
        ('wholesale_bulk', 7),
      ]) {
        await store.catalog.setProductBasePriceForList(
          productId: 'audit-price-list',
          priceListId: price.$1,
          amount: price.$2,
          currencyCode: 'USD',
        );
      }

      await tester.pumpWidget(_wrap(SalesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));

      await tester.tap(
        find.widgetWithText(ChoiceChip, tr.text('wholesale_price')),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Price List Probe').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      void expectCartPrice(double amount) {
        final formatted = formatUsdReferenceAmount(
          amount,
          store.runtime.profile,
        );
        expect(
          find.textContaining('AUD-LIST • $formatted'),
          findsOneWidget,
        );
      }

      expectCartPrice(9);

      await tester.tap(
        find.widgetWithText(ChoiceChip, tr.text('bulk_wholesale_price')),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expectCartPrice(7);

      await tester.tap(
        find.widgetWithText(ChoiceChip, tr.text('retail_price')),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expectCartPrice(12);
      expect(tester.takeException(), isNull);
    },
  );
}
