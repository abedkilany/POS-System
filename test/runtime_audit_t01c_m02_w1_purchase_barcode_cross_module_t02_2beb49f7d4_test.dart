// T02 targeted integration: b017e0333bb0aa2d64d0fd5009a0f20ec7540bfa
// Original witness: test/runtime_audit_t01c_m02_w1_purchase_barcode_cross_module_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'package:drift/drift.dart' hide isNotNull;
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

  // AUD-T01C-M02-W1-BAR-004-X-01: purchase quick-product generation reaches its selected catalog receiver.
  // AUD-T01C-M02-W1-BAR-004-R-01: repeated generation replaces the shared draft value and persists one product.
  testWidgets(
    'purchase quick product barcode reaches selected product and replaces its generated draft value',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: 'm02-w1-barcode-supplier',
          name: 'M02 barcode supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: PurchasesPage(store: store),
        ),
      );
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
      await tester.tap(find.text('M02 barcode supplier').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('add_product')).last);
      await tester.pumpAndSettle();

      final productName = 'M02 purchase barcode product';
      final nameField = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText?.startsWith(
                  tr.text('product_name'),
                ) ==
                true,
      );
      await tester.enterText(nameField, productName);
      final availableUnit = store.catalog.units.first;
      final unitValue = availableUnit.code.isNotEmpty
          ? availableUnit.code
          : availableUnit.nameEn;
      final unitField = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText?.startsWith(tr.text('unit')) == true,
      );
      await tester.tap(unitField);
      await tester.pumpAndSettle();
      await tester.tap(find.text(unitValue).last);
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip(tr.text('generate_barcode')));
      await tester.pumpAndSettle();
      final barcodeField = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText?.startsWith(tr.text('barcode')) ==
                true,
      );
      final firstGenerated =
          tester.widget<TextFormField>(barcodeField).controller!.text;
      expect(firstGenerated, matches(RegExp(r'^\d{13}$')));
      await tester.tap(find.byTooltip(tr.text('generate_barcode')));
      await tester.pumpAndSettle();
      final generated =
          tester.widget<TextFormField>(barcodeField).controller!.text;
      expect(generated, matches(RegExp(r'^\d{13}$')));
      expect(generated, isNot(firstGenerated));

      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle();
      final created = store.catalog.products.singleWhere(
        (product) => product.name == productName,
      );
      expect(created.barcode, generated);
      expect(
        store.catalog.products.where((product) => product.name == productName),
        hasLength(1),
      );
      expect(find.text(productName), findsOneWidget);
      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT barcode FROM products WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(created.id)],
      ).getSingle();
      expect(persisted.read<String>('barcode'), generated);
    },
  );
}
