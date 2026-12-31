import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/features/reports/reports_page.dart';
import 'package:ventio/models/sale_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-RPT017-CROSS-MODULE
  testWidgets('reports monthly sales card reflects a persisted sales record',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    const productId = 'm01-w3-rpt017-cross-product';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-RPT017-CROSS',
        name: 'Operational summary sales item',
        stock: 5,
        price: 20,
        cost: 7,
      ),
    );
    final sale = await store.commerce.createSale(
      customerName: 'Operational summary cross-module customer',
      paymentMethod: 'Cash',
      paymentStatus: 'paid',
      items: const <SaleItem>[
        SaleItem(
          productId: productId,
          productName: 'Operational summary sales item',
          unitPrice: 20,
          quantity: 2,
          unitName: 'pcs',
        ),
      ],
    );
    final persisted = await SqliteMigrationManager.database!.customSelect(
      'SELECT id, invoice_no, transaction_amount, status, deleted_at '
      'FROM sales WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(sale.id)],
    ).getSingle();
    expect(persisted.read<String>('id'), sale.id);
    expect(persisted.read<String>('invoice_no'), sale.invoiceNo);
    expect(persisted.read<double>('transaction_amount'), 40);
    expect(persisted.read<String>('deleted_at'), '');

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: ReportsPage(store: store),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(ReportsPage)));
    expect(find.text(tr.text('monthly_sales')), findsOneWidget);
    expect(
      find.text(formatUsdReferenceAmount(40, store.runtime.profile)),
      findsOneWidget,
    );
    expect(tester.takeException(), isNull);
  });
}
