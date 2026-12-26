import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/sales/quotations_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-QUO005-CALC repeated quotation quantity persists the fixture-derived total',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w2-quotation-saved-total';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W2-QUOTATION-SAVED-TOTAL',
          name: 'M01 W2 quotation saved total item',
          stock: 0,
          price: 17.50,
          cost: 8,
        ),
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: QuotationsPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(QuotationsPage)));

      await tester.tap(find.byTooltip(tr.text('new_quotation')).first);
      await tester.pumpAndSettle();
      final addProduct = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('add_product'),
      );
      for (var i = 0; i < 3; i++) {
        await tester.tap(addProduct);
        await tester.pumpAndSettle();
        await tester.tap(find.text('M01 W2 quotation saved total item').last);
        await tester.pumpAndSettle();
      }

      const expectedQuantity = 3.0;
      const expectedUnitPrice = 17.50;
      const expectedTotal = expectedQuantity * expectedUnitPrice;
      expect(find.text('3 x 17.50'), findsOneWidget);
      expect(find.text('${tr.text('total')}: 52.50 USD'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      final quotation = store.commerce.saleQuotations.single;
      expect(quotation.items, hasLength(1));
      expect(quotation.items.single.productId, productId);
      expect(quotation.items.single.quantity, expectedQuantity);
      expect(quotation.items.single.unitPrice, expectedUnitPrice);
      expect(quotation.items.single.lineTotal, expectedTotal);
      expect(quotation.total, expectedTotal);

      final persistedLine = await SqliteMigrationManager.database!.customSelect(
        'SELECT quantity, unit_price FROM sale_quotation_items '
        'WHERE sale_quotation_id = ? AND product_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(quotation.id),
          const Variable<String>(productId),
        ],
      ).getSingle();
      expect((persistedLine.read<num>('quantity')).toDouble(), expectedQuantity);
      expect(
        (persistedLine.read<num>('unit_price')).toDouble(),
        expectedUnitPrice,
      );
      expect(
        (persistedLine.read<num>('quantity')).toDouble() *
            (persistedLine.read<num>('unit_price')).toDouble(),
        expectedTotal,
      );
    },
  );
}
