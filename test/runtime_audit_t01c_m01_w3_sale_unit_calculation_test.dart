import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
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
    'AUD-T01C-M01-W3-SAL015-CALCULATION: posted sale preserves selected price-list amount and draft quantity',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w3-sal015-calculation-product';
      const productName = 'M01 W3 sale calculation product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-SAL015',
          name: productName,
          stock: 10,
          price: 12,
          cost: 4,
        ),
      );
      await store.catalog.setProductBasePriceForList(
        productId: productId,
        priceListId: 'wholesale',
        amount: 9,
        currencyCode: 'USD',
      );

      await tester.pumpWidget(_wrap(SalesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(
        find.widgetWithText(ChoiceChip, tr.text('wholesale_price')),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(productName).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(productName).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.tap(find.byKey(const ValueKey('SalesContinuePaymentDesktop')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(
        find.widgetWithText(ChoiceChip, tr.text('payment_card')),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('SalesConfirmPaymentButton')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final database = SqliteMigrationManager.database!;
      final saleLine = await database.customSelect(
        '''
        SELECT s.id AS sale_id, s.total, si.quantity, si.unit_price
        FROM sales s
        JOIN sale_items si ON si.sale_id = s.id
        WHERE s.deleted_at = '' AND si.product_id = ?
        ''',
        variables: const <Variable<Object>>[Variable<String>(productId)],
      ).getSingle();
      final persistedQuantity = (saleLine.data['quantity'] as num).toDouble();
      final persistedUnitPrice =
          (saleLine.data['unit_price'] as num).toDouble();
      final persistedSaleTotal = (saleLine.data['total'] as num).toDouble();

      // Independent fixture arithmetic: two taps at the selected $9 wholesale
      // price yield two units and an $18 sale total.
      const expectedQuantity = 2.0;
      const expectedUnitPrice = 9.0;
      const expectedTotal = expectedQuantity * expectedUnitPrice;
      expect(persistedQuantity, expectedQuantity);
      expect(persistedUnitPrice, expectedUnitPrice);
      expect(persistedSaleTotal, expectedTotal);
      expect(tester.takeException(), isNull);
    },
  );
}
