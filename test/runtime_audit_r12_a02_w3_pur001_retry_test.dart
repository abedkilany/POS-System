import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'purchase dialog ignores a second in-flight draft save callback',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.commerce.addOrUpdateSupplier(const Supplier(
        id: 'r12-pur001-supplier',
        name: 'R12 retry supplier',
        phone: '',
        address: '',
        notes: '',
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'r12-pur001-product',
        code: 'R12-PUR001',
        name: 'R12 retry product',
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
        home: PurchasesPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final pageContext = tester.element(find.byType(PurchasesPage));
      final tr = AppLocalizations.of(pageContext);
      await tester.tap(find.text(tr.text('new_purchase')).first);
      await tester.pumpAndSettle();

      await tester.tap(find.text(tr.text('search_product')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('R12 retry product').last);
      await tester.pumpAndSettle();
      final quantity = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('quantity'),
      ).last;
      final cost = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('unit_cost'),
      ).last;
      await tester.enterText(quantity, '2');
      await tester.enterText(cost, '4');
      await tester.tap(find.text(tr.text('add_product_to_purchase')).last);
      await tester.pumpAndSettle();

      final save = find.widgetWithText(FilledButton, tr.text('save')).last;
      final submit = tester.widget<FilledButton>(save).onPressed!;
      submit();
      submit();
      await tester.pumpAndSettle();
      if (find.text(tr.text('update_supplier_prices')).evaluate().isNotEmpty) {
        await tester.tap(find.text(tr.text('no')).last);
        await tester.pumpAndSettle();
      }

      expect(store.commerce.purchases, hasLength(1));
      final draft = store.commerce.purchases.single;
      expect(draft.isDraft, isTrue);
      expect(draft.supplierId, 'r12-pur001-supplier');
      expect(draft.items, hasLength(1));
      expect(draft.items.single.quantity, 2);
      expect(await SqliteMigrationManager.database!.customSelect(
        'SELECT id FROM purchases',
      ).get(), hasLength(1));
      final persistedItems = await SqliteMigrationManager.database!.customSelect(
        'SELECT purchase_id, quantity FROM purchase_items',
      ).get();
      expect(persistedItems, hasLength(1));
      expect(persistedItems.single.read<String>('purchase_id'), draft.id);
      expect(persistedItems.single.read<double>('quantity'), 2);
    },
  );
}
