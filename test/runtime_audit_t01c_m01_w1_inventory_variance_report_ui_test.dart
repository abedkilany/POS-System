import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/features/accounting/accounting_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'RPT-016.normal owner route shows the approved inventory count variance row',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w1-rpt016-ui-product';
      const productName = 'M01 W1 Variance UI Product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-RPT016-UI',
          name: productName,
          stock: 0,
          cost: 4,
        ),
      );
      final warehouse = await store.inventory.createWarehouse(
        name: 'M01 W1 Variance UI Warehouse',
        code: 'M01-W1-RPT016-WH',
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: warehouse.id,
        quantityDelta: 5,
        reason: 'M01 W1 visible variance report fixture',
      );
      final session = await store.inventory.createInventoryCountSession(
        notes: 'M01 W1 visible variance report fixture',
        warehouseId: warehouse.id,
        warehouseName: warehouse.name,
      );
      await store.inventory.countInventoryLine(
        sessionId: session.id,
        productId: productId,
        countedQty: 6,
      );
      await store.inventory.approveInventoryCount(session.id);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      await tester.tap(find.text('Financial reports').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('inventory')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final varianceTitle = find.text('Inventory count variances');
      expect(varianceTitle, findsOneWidget);
      await tester.tap(varianceTitle);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final varianceTable = find.ancestor(
        of: find.text(session.countNo),
        matching: find.byType(DataTable),
      );
      expect(varianceTable, findsOneWidget);
      expect(
        find.descendant(of: varianceTable, matching: find.text(productName)),
        findsOneWidget,
      );
      expect(
        find.descendant(of: varianceTable, matching: find.text('5.000')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: varianceTable, matching: find.text('6.000')),
        findsOneWidget,
      );
      expect(
        find.descendant(of: varianceTable, matching: find.text('1.000')),
        findsOneWidget,
      );
    },
  );
}
