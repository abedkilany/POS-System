import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _salesApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'CUS-001.normal quick customer dialog creates one durable customer row',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-cus001-product',
          code: 'M01-W1-CUS001',
          name: 'M01 W1 Customer Create Product',
          stock: 4,
          price: 12,
          cost: 5,
        ),
      );

      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('M01 W1 Customer Create Product').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.text(tr.text('continue_payment')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final addCustomer = find.byTooltip(tr.text('add_customer'));
      expect(addCustomer, findsOneWidget);
      await tester.tap(addCustomer);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      Finder customerField(String label) => find.byWidgetPredicate(
            (widget) =>
                widget is TextFormField && widget.decoration.labelText == label,
          );

      await tester.enterText(
          customerField(tr.text('customer_name')), 'M01 W1 Quick Customer');
      await tester.enterText(customerField(tr.text('phone')), '555-71001');
      await tester.enterText(customerField(tr.text('address')), 'W1 quick address');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final database = SqliteMigrationManager.database!;
      final rows = await database.customSelect(
        'SELECT id, name, phone, address, deleted_at FROM customers WHERE name = ?',
        variables: const <Variable<Object>>[
          Variable<String>('M01 W1 Quick Customer'),
        ],
      ).get();
      expect(rows, hasLength(1));
      expect(rows.single.read<String>('name'), 'M01 W1 Quick Customer');
      expect(rows.single.read<String>('phone'), '555-71001');
      expect(rows.single.read<String>('address'), 'W1 quick address');
      expect(rows.single.read<String>('deleted_at'), isEmpty);
      expect(
        store.commerce.customers
            .where((customer) => customer.id == rows.single.read<String>('id')),
        hasLength(1),
      );

      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    },
  );
}
