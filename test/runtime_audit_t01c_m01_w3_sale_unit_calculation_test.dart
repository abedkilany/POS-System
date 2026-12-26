import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/features/sales/sales_page.dart';
import 'package:ventio/models/product.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SAL015-CALCULATION
  testWidgets('barcode sale unit uses its configured price and conversion',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    const barcode = 'M01-W3-SAL015-BOX-BARCODE';
    await store.catalog.addOrUpdateProduct(
      support
          .phase5Product(
            id: 'm01-w3-sal015-calculation-product',
            code: 'M01-W3-SAL015-CALC',
            name: 'Sale unit calculation item',
            stock: 5,
            price: 9,
            cost: 4,
          )
          .copyWith(
            saleUnits: const <ProductSaleUnit>[
              ProductSaleUnit(
                id: 'box',
                name: 'Box',
                conversionToBase: 6,
                price: 50,
                barcode: barcode,
              ),
            ],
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
      home: Scaffold(body: SalesPage(store: store)),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
    final barcodeField = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == tr.text('scan_barcode'),
    );
    await tester.enterText(barcodeField, barcode);
    await tester.tap(find.text(tr.text('add_to_cart')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final amount = formatUsdReferenceAmount(50, store.runtime.profile);
    expect(find.textContaining('M01-W3-SAL015-CALC • $amount • 1 Box'),
        findsOneWidget);
    expect(find.byIcon(Icons.warning_amber_rounded), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
