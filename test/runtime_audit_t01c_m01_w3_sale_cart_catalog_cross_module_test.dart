import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SAL015-CROSS-MODULE
  testWidgets('sales cart resolves a Catalog price list for its product line',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    const productId = 'm01-w3-sal015-cross-product';
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: productId,
        code: 'M01-W3-SAL015-CROSS',
        name: 'Catalog sale boundary item',
        stock: 7,
        price: 12,
        cost: 4,
      ),
    );
    await store.catalog.setProductBasePriceForList(
      productId: productId,
      priceListId: 'wholesale',
      amount: 9,
      currencyCode: 'USD',
    );
    final persistedProduct = await SqliteMigrationManager.database!.customSelect(
      'SELECT id, code, name, price, stock FROM products '
      'WHERE id = ? AND deleted_at = \'\'',
      variables: const <Variable<Object>>[Variable<String>(productId)],
    ).getSingle();
    expect(persistedProduct.read<String>('id'), productId);
    expect(persistedProduct.read<String>('code'), 'M01-W3-SAL015-CROSS');
    expect(persistedProduct.read<double>('stock'), 7);

    await tester.pumpWidget(MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    await tester.tap(
      find.widgetWithText(ChoiceChip, tr.text('wholesale_price')),
    );
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Catalog sale boundary item').first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final amount = formatUsdReferenceAmount(9, store.runtime.profile);
    expect(find.textContaining('M01-W3-SAL015-CROSS • $amount • 1'),
        findsOneWidget);
    expect(find.text('${tr.text('items')}: 1'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
