import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/purchases/purchase_workstation_page.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W2-PRD-020-X-01 saved supplier price becomes purchase workstation suggested cost',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final product = support.phase5Product(
        id: 'w2-prd020-consumer-product',
        code: 'W2-PRD020-CONSUMER',
        stock: 5,
        price: 17,
        cost: 6,
      );
      await store.catalog.addOrUpdateProduct(product);
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: 'w2-prd020-consumer-supplier',
          name: 'W2 PRD020 Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        const Supplier(
          id: 'w2-prd020-competing-supplier',
          name: 'W2 Competing Supplier',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await store.commerce.addOrUpdateSupplierProductPrice(
        SupplierProductPrice(
          id: 'w2-prd020-consumer-price',
          productId: product.id,
          supplierId: 'w2-prd020-consumer-supplier',
          cost: 4.5,
          currency: 'USD',
        ),
      );
      await store.commerce.addOrUpdateSupplierProductPrice(
        SupplierProductPrice(
          id: 'w2-prd020-competing-price',
          productId: product.id,
          supplierId: 'w2-prd020-competing-supplier',
          cost: 2.25,
          currency: 'USD',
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

      final supplierDropdown =
          find.byType(DropdownButtonFormField<String>).first;
      await tester.tap(supplierDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('W2 PRD020 Supplier').last);
      await tester.pumpAndSettle();
      await tester.tap(find.text(product.name).first);
      await tester.pumpAndSettle();

      final costField = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byType(TextField),
      ).at(1);
      expect(tester.widget<TextField>(costField).controller!.text, '4.50');
    },
  );
}
