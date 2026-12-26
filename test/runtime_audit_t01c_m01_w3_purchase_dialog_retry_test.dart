import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _countRows(String table, String where, List<Object> values) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table WHERE $where',
    variables: values.map((value) => Variable<Object>(value)).toList(),
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'purchase dialog repeated in-flight save callback writes one durable draft',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w3-purchase-dialog-retry-product';
      const supplierId = 'm01-w3-purchase-dialog-retry-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-DIALOG-RETRY',
          name: 'M01 W3 dialog retry product',
          stock: 0,
          price: 17,
          cost: 6,
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W3 dialog retry supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );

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
      final tr = AppLocalizations.of(
        tester.element(find.byType(PurchasesPage)),
      );
      await tester.tap(find.text(tr.text('new_purchase')).first);
      await tester.pumpAndSettle();

      final supplierField = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('supplier'),
      );
      await tester.tap(supplierField.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M01 W3 dialog retry supplier').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(tr.text('search_product')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M01 W3 dialog retry product').last);
      await tester.pumpAndSettle();

      final quantity = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('quantity'),
      ).last;
      final unitCost = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('unit_cost'),
      ).last;
      await tester.enterText(quantity, '2');
      await tester.enterText(unitCost, '6');
      await tester.tap(find.text(tr.text('add_product_to_purchase')).last);
      await tester.pumpAndSettle();

      final save = find.widgetWithText(FilledButton, tr.text('save')).last;
      final submit = tester.widget<FilledButton>(save).onPressed!;
      submit();
      submit();
      await tester.pumpAndSettle();

      final drafts = store.commerce.purchases;
      expect(drafts, hasLength(1));
      expect(drafts.single.isDraft, isTrue);
      expect(drafts.single.supplierId, supplierId);
      expect(drafts.single.items, hasLength(1));
      expect(drafts.single.items.single.quantity, 2);
      expect(drafts.single.items.single.unitCost, 6);
      expect(drafts.single.subtotal, 12);
      expect(await _countRows('purchases', '1 = 1', const []), 1);
      expect(
        await _countRows('purchase_items', '1 = 1', const []),
        1,
      );
      expect(await store.inventory.totalStockFromSqlite(productId), 0);
    },
  );
}
