import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/purchases/purchase_workstation_page.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'draft purchase totals use fixture quantity and cost in both entry points',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w3-draft-calculation-product';
      const supplierId = 'm01-w3-draft-calculation-supplier';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W3-DRAFT-CALC',
          name: 'M01 W3 draft calculation product',
          stock: 0,
          price: 17,
          cost: 6,
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: supplierId,
          name: 'M01 W3 draft calculation supplier',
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
        home: PurchaseWorkstationPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final workstationTr = AppLocalizations.of(
        tester.element(find.byType(PurchaseWorkstationPage)),
      );
      final supplierDropdown = find.widgetWithText(
        DropdownButtonFormField<String>,
        workstationTr.text('supplier'),
      );
      await tester.tap(supplierDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M01 W3 draft calculation supplier').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M01 W3 draft calculation product').first);
      await tester.pumpAndSettle();
      final workstationFields = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      );
      await tester.enterText(workstationFields.at(0), '3');
      await tester.enterText(workstationFields.at(1), '6');
      await tester.tap(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.byIcon(Icons.add),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(
          SwitchListTile,
          workstationTr.text('receive_now'),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, workstationTr.text('draft')),
      );
      await tester.pumpAndSettle();

      final workstationDraft = store.commerce.purchases.single;
      expect(workstationDraft.isDraft, isTrue);
      expect(workstationDraft.items.single.quantity, 3);
      expect(workstationDraft.items.single.unitCost, 6);
      expect(workstationDraft.subtotal, 18);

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
      final pageTr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      await tester.tap(find.text(pageTr.text('new_purchase')).first);
      await tester.pumpAndSettle();
      final dialogSupplier = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == pageTr.text('supplier'),
      );
      await tester.tap(dialogSupplier.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M01 W3 draft calculation supplier').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(pageTr.text('search_product')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M01 W3 draft calculation product').last);
      await tester.pumpAndSettle();
      final quantityField = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == pageTr.text('quantity'),
      ).last;
      final costField = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == pageTr.text('unit_cost'),
      ).last;
      await tester.enterText(quantityField, '2');
      await tester.enterText(costField, '6');
      await tester.tap(find.text(pageTr.text('add_product_to_purchase')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(pageTr.text('save')).last);
      await tester.pumpAndSettle();

      final dialogDraft = store.commerce.purchases.singleWhere(
        (purchase) => purchase.id != workstationDraft.id,
      );
      expect(dialogDraft.isDraft, isTrue);
      expect(dialogDraft.items.single.quantity, 2);
      expect(dialogDraft.items.single.unitCost, 6);
      expect(dialogDraft.subtotal, 12);

      for (final expected in <({String id, double quantity, double total})>[
        (id: workstationDraft.id, quantity: 3, total: 18),
        (id: dialogDraft.id, quantity: 2, total: 12),
      ]) {
        final row = await SqliteMigrationManager.database!.customSelect(
          'SELECT quantity, unit_cost FROM purchase_items WHERE purchase_id = ?',
          variables: <Variable<Object>>[Variable<String>(expected.id)],
        ).getSingle();
        final quantity = row.read<double>('quantity');
        final unitCost = row.read<double>('unit_cost');
        expect(quantity, expected.quantity);
        expect(unitCost, 6);
        expect(quantity * unitCost, expected.total);
      }
      expect(await store.inventory.totalStockFromSqlite(productId), 0);
    },
  );
}
