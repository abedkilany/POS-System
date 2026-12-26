import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/warehouse.dart';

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
    'CUS-001.cross_module quick-created customer identity is persisted on the sale',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w1-cus001-link-product';
      const customerName = 'M01 W1 Linked Quick Customer';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-CUS001-LINK',
          name: 'M01 W1 Customer Link Product',
          stock: 0,
          price: 10,
          cost: 4,
        ),
      );
      await store.inventory.adjustStock(
        productId: productId,
        warehouseId: Warehouse.defaultId,
        quantityDelta: 5,
        reason: 'M01 W1 quick customer sale-link fixture',
      );

      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('M01 W1 Customer Link Product').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      await tester.tap(find.text(tr.text('continue_payment')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('add_customer')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      Finder customerField(String label) => find.byWidgetPredicate(
            (widget) =>
                widget is TextFormField && widget.decoration.labelText == label,
          );
      await tester.enterText(customerField(tr.text('customer_name')), customerName);
      await tester.enterText(customerField(tr.text('phone')), '555-71017');
      await tester.enterText(customerField(tr.text('address')), 'W1 linked sale');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final customerRows = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, name FROM customers WHERE name = ? AND deleted_at = ?',
        variables: const <Variable<Object>>[
          Variable<String>(customerName),
          Variable<String>(''),
        ],
      ).get();
      expect(customerRows, hasLength(1));
      final customerId = customerRows.single.read<String>('id');
      expect(customerRows.single.read<String>('name'), customerName);
      await tester.tap(find.widgetWithText(ChoiceChip, tr.text('credit_unpaid')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byKey(const ValueKey('SalesConfirmPaymentButton')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final sales = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, customer_id, customer_name FROM sales WHERE customer_id = ?',
        variables: <Variable<Object>>[Variable<String>(customerId)],
      ).get();
      expect(sales, hasLength(1));
      expect(sales.single.read<String>('customer_id'), customerId);
      expect(sales.single.read<String>('customer_name'), customerName);
      expect(
        store.commerce.customers
            .where((customer) => customer.id == customerId),
        hasLength(1),
      );
    },
  );
}
