import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchases_page.dart';
import 'package:ventio/models/supplier.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _productId = 'm01-w3-pur015-reversal-product';
const _supplierId = 'm01-w3-pur015-reversal-supplier';

Future<AppStore> _readyStore() async {
  final store = await support.readyPhase5SqliteStore();
  await store.commerce.addOrUpdateSupplier(
    const Supplier(
      id: _supplierId,
      name: 'M01 W3 PUR015 supplier',
      phone: '555-0150',
      address: 'M01 W3 purchase fixture',
      notes: '',
    ),
  );
  await store.catalog.addOrUpdateProduct(
    support.phase5Product(
      id: _productId,
      code: 'M01-W3-PUR015',
      name: 'M01 W3 PUR015 draft product',
      stock: 0,
      price: 10,
      cost: 6,
    ),
  );
  return store;
}

Future<int> _count(String table) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM $table',
  ).getSingle();
  return row.read<int>('n');
}

Widget _purchasesApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: PurchasesPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-PUR015-REVERSAL
  testWidgets(
    'removing an unsaved purchase line restores the empty draft without stock or journal effects',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await _readyStore();
      await tester.pumpWidget(_purchasesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(PurchasesPage)));
      await tester.tap(find.text(tr.text('new_purchase')).first);
      await tester.pumpAndSettle();

      final supplierField = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('supplier'),
      );
      await tester.tap(supplierField.last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M01 W3 PUR015 supplier').last);
      await tester.pumpAndSettle();

      Future<void> readInitialState() async {
        expect(find.text('M01 W3 PUR015 draft product'), findsNothing);
        expect(await _count('purchases'), 0);
        expect(await _count('purchase_items'), 0);
        expect(await store.inventory.totalStockFromSqlite(_productId), 0);
        final purchaseJournals = await SqliteMigrationManager.database!
            .customSelect(
          "SELECT COUNT(*) AS n FROM journal_entries "
          "WHERE reference_type = 'purchase'",
        ).getSingle();
        expect(purchaseJournals.read<int>('n'), 0);
      }

      await readInitialState();
      await tester.tap(find.text(tr.text('search_product')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.text('M01 W3 PUR015 draft product').last);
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
      expect(find.text('M01 W3 PUR015 draft product'), findsOneWidget);
      expect(find.byIcon(Icons.delete_outline), findsOneWidget);
      expect(
        find.text(
          '${tr.text('total')}: ${formatUsdReferenceAmount(12, store.runtime.profile)}',
        ),
        findsOneWidget,
      );
      expect(await _count('purchases'), 0);
      expect(await _count('purchase_items'), 0);
      expect(await store.inventory.totalStockFromSqlite(_productId), 0);

      await tester.tap(find.byIcon(Icons.delete_outline).first);
      await tester.pumpAndSettle();
      await readInitialState();
      expect(
        find.text(
          '${tr.text('total')}: ${formatUsdReferenceAmount(0, store.runtime.profile)}',
        ),
        findsOneWidget,
      );
      expect(tester.takeException(), isNull);
    },
  );
}
