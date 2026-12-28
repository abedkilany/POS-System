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
    'replayed quotation product selection applies once while a new selection increments quantity',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'r12-quo005-product';
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: productId,
        code: 'R12-QUO005',
        name: 'Quotation retry product',
        stock: 0,
        price: 10,
        cost: 4,
      ));

      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: QuotationsPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(QuotationsPage)),
      );
      await tester.tap(find.text(tr.text('new_quotation')).first);
      await tester.pumpAndSettle();

      Finder productPicker() => find.byWidgetPredicate(
            (widget) =>
                widget is DropdownButtonFormField<String> &&
                widget.decoration?.labelText == tr.text('add_product'),
          );
      final initialPicker = tester.widget<DropdownButtonFormField<String>>(
        productPicker().last,
      );
      final sameIntent = initialPicker.onChanged!;
      sameIntent(productId);
      sameIntent(productId);
      await tester.pumpAndSettle();

      expect(find.text('Quotation retry product'), findsOneWidget);
      expect(find.text('1 x 10.00'), findsOneWidget);
      final db = SqliteMigrationManager.database!;
      expect(await db.customSelect('SELECT id FROM sale_quotations').get(),
          isEmpty);

      final nextPicker = tester.widget<DropdownButtonFormField<String>>(
        productPicker().last,
      );
      nextPicker.onChanged!(productId);
      await tester.pumpAndSettle();

      expect(find.text('2 x 10.00'), findsOneWidget);
      expect(await db.customSelect('SELECT id FROM sale_quotations').get(),
          isEmpty);
    },
  );
}
