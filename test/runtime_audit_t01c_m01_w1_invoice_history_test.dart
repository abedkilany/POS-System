import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/purchase_item.dart';
import 'package:ventio/models/sale_item.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapSalesPage(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

Future<Map<String, int>> _invoiceHistoryMutationCounts() async {
  final row = await SqliteMigrationManager.database!.customSelect(
    '''
      SELECT
        (SELECT COUNT(*) FROM sales) AS sales_count,
        (SELECT COUNT(*) FROM sale_items) AS sale_items_count,
        (SELECT COUNT(*) FROM stock_movements) AS stock_movements_count,
        (SELECT COUNT(*) FROM sync_events) AS sync_events_count
    ''',
  ).getSingle();
  return <String, int>{
    'sales': row.read<int>('sales_count'),
    'sale_items': row.read<int>('sale_items_count'),
    'stock_movements': row.read<int>('stock_movements_count'),
    'sync_events': row.read<int>('sync_events_count'),
  };
}

Future<void> _setSalesViewer(AppStore store) async {
  const grants = <String>{AppPermission.salesView};
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'm01-w1-invoice-history-viewer',
      fullName: 'M01 W1 invoice history viewer',
      username: 'm01-w1-invoice-history-viewer',
      roleId: 'm01-w1-invoice-history-viewer-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: 'M01 W1 invoice history viewer',
    permissions: grants,
    rememberLogin: false,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'sales viewer can search and inspect persisted invoice history',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final setup = (await tester.runAsync(() async {
        final store = await support.readyPhase5SqliteStore();
        await store.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: 'm01-w1-invoice-history-product',
            code: 'M01-W1-HISTORY',
            name: 'M01 W1 invoice history product',
            stock: 0,
            price: 10,
            cost: 4,
          ),
        );
        await store.commerce.createPurchase(
          supplierId: 'm01-w1-invoice-history-supplier',
          supplierName: 'M01 W1 invoice history supplier',
          receiveNow: true,
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <PurchaseItem>[
            PurchaseItem(
              productId: 'm01-w1-invoice-history-product',
              productName: 'M01 W1 invoice history product',
              quantity: 5,
              unitCost: 4,
            ),
          ],
        );
        final sale = await store.commerce.createSale(
          customerId: 'm01-w1-invoice-history-customer',
          customerName: 'M01 W1 invoice history customer',
          paymentMethod: 'Credit',
          paymentStatus: 'credit',
          items: const <SaleItem>[
            SaleItem(
              productId: 'm01-w1-invoice-history-product',
              productName: 'M01 W1 invoice history product',
              quantity: 2,
              unitPrice: 10,
            ),
          ],
        );
        await _setSalesViewer(store);
        final headers = await SqliteMigrationManager.database!.customSelect(
          'SELECT id, invoice_no, customer_name FROM sales WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(sale.id)],
        ).get();
        final items = await SqliteMigrationManager.database!.customSelect(
          'SELECT sale_id, product_name, quantity, unit_price '
          'FROM sale_items WHERE sale_id = ?',
          variables: <Variable<Object>>[Variable<String>(sale.id)],
        ).get();
        return (store: store, sale: sale, headers: headers, items: items);
      }))!;
      expect(setup.headers, hasLength(1));
      expect(setup.headers.single.read<String>('id'), setup.sale.id);
      expect(setup.headers.single.read<String>('invoice_no'), setup.sale.invoiceNo);
      expect(setup.headers.single.read<String>('customer_name'),
          'M01 W1 invoice history customer');
      expect(setup.items, hasLength(1));
      expect(setup.items.single.read<String>('sale_id'), setup.sale.id);
      expect(setup.items.single.read<String>('product_name'),
          'M01 W1 invoice history product');
      expect(setup.items.single.read<double>('quantity'), 2);
      expect(setup.items.single.read<double>('unit_price'), 10);
      final persistedCountsBefore =
          await tester.runAsync(_invoiceHistoryMutationCounts);

      await tester.pumpWidget(_wrapSalesPage(SalesPage(store: setup.store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      expect(setup.store.security.canViewSales, isTrue);
      expect(setup.store.security.canSell, isFalse);
      final recent = find.widgetWithText(
        OutlinedButton,
        tr.text('recent_invoices'),
      );
      expect(recent, findsOneWidget);
      expect(tester.widget<OutlinedButton>(recent).onPressed, isNotNull);
      await tester.tap(recent);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final invoice = find.text(setup.sale.invoiceNo);
      expect(invoice, findsOneWidget);
      await tester.tap(invoice);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('M01 W1 invoice history product'), findsOneWidget);
      expect(find.text('M01 W1 invoice history customer'), findsOneWidget);

      final search = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.hintText == tr.text('search'),
      );
      expect(search, findsOneWidget);
      await tester.enterText(search, 'M01-W1-NO-SUCH-INVOICE');
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('no_sales')), findsOneWidget);

      final persistedCountsAfter =
          await tester.runAsync(_invoiceHistoryMutationCounts);
      expect(persistedCountsBefore, isNotNull);
      expect(persistedCountsAfter, persistedCountsBefore);
      expect(tester.takeException(), isNull);
    },
  );
}
