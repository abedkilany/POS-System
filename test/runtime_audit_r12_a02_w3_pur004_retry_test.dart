import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'purchase dialog ignores replay of an in-flight received purchase save',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.commerce.addOrUpdateSupplier(const Supplier(
        id: 'r12-pur004-supplier',
        name: 'R12 received supplier',
        phone: '',
        address: '',
        notes: '',
      ));
      await store.catalog.addOrUpdateProduct(support.phase5Product(
        id: 'r12-pur004-product',
        code: 'R12-PUR004',
        name: 'R12 received product',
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
      await tester.tap(find.text('R12 received product').last);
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
      await tester.tap(find.widgetWithText(
        SwitchListTile,
        tr.text('receive_now'),
      ));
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
      final purchase = store.commerce.purchases.single;
      expect(purchase.isReceived, isTrue);
      expect(purchase.supplierId, 'r12-pur004-supplier');
      expect(await store.inventory.totalStockFromSqlite('r12-pur004-product'), 2);
      final db = SqliteMigrationManager.database!;
      final purchases = await db.customSelect(
        'SELECT id FROM purchases WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      final lines = await db.customSelect(
        'SELECT purchase_id FROM purchase_items WHERE purchase_id = ?',
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      final createEvents = await db.customSelect(
        "SELECT id FROM sync_events WHERE entity_type = 'purchase' AND entity_id = ? AND operation = 'create'",
        variables: <Variable<Object>>[Variable<String>(purchase.id)],
      ).get();
      expect(purchases, hasLength(1));
      expect(lines, hasLength(1));
      expect(createEvents, hasLength(1));
    },
  );
}
