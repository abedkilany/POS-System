import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapHeldCartPage(Widget child) => MaterialApp(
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
    'holding a sale cart persists its item and empties the active cart',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-held-cart-product',
          code: 'M01-W1-HOLD',
          name: 'M01 W1 held cart probe',
          stock: 7,
          price: 18,
          cost: 6,
        ),
      );

      await tester.pumpWidget(_wrapHeldCartPage(SalesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.text('M01 W1 held cart probe').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.widgetWithText(TextButton, tr.text('hold')), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, tr.text('hold')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final name = find.byType(TextField);
      expect(name, findsOneWidget);
      await tester.enterText(name, 'M01 W1 evening cart');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('hold')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final serialized = LocalDatabaseService.getString('sale_held_carts_v1');
      expect(serialized, isNotNull);
      final carts = jsonDecode(serialized!) as List<dynamic>;
      expect(carts, hasLength(1));
      final cart = Map<String, dynamic>.from(carts.single as Map);
      expect(cart['name'], 'M01 W1 evening cart');
      final items = cart['items'] as List<dynamic>;
      expect(items, hasLength(1));
      final item = Map<String, dynamic>.from(items.single as Map);
      expect(item['productId'], 'm01-w1-held-cart-product');
      expect(item['productName'], 'M01 W1 held cart probe');
      expect(item['quantity'], 1);
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
