import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/models/supplier.dart';
import 'package:ventio/models/supplier_product_price.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(() async {
    await support.shutdownPhase5SqliteStoreForTesting();
  });

  testWidgets(
    'AUD-T01C-M02-W2-PRD-021-X-01 product editor removal persists through supplier pricing owner',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const productId = 'w2-prd-021-product';
      const supplierId = 'w2-prd-021-supplier';
      const priceId = 'w2-prd-021-supplier-price';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'W2-PRD-021',
          name: 'Supplier removal product',
          stock: 0,
        ),
      );
      await store.commerce.addOrUpdateSupplier(
        Supplier(
          id: supplierId,
          name: 'Supplier removal source',
          phone: '',
          address: '',
          notes: '',
        ),
      );
      await store.commerce.addOrUpdateSupplierProductPrice(
        SupplierProductPrice(
          id: priceId,
          productId: productId,
          supplierId: supplierId,
          cost: 8.5,
          supplierSku: 'SUP-W2-021',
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
        home: Scaffold(body: ProductsPage(store: store)),
      ));
      await tester.pumpAndSettle();
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      final removePrice = find.descendant(
        of: find.byType(AlertDialog),
        matching: find.byTooltip(tr.text('delete')),
      );
      await tester.scrollUntilVisible(
        removePrice,
        250,
        scrollable: find.byType(Scrollable).last,
      );
      expect(removePrice, findsOneWidget);
      await tester.tap(removePrice);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      final durablePrice = await SqliteMigrationManager.database!
          .customSelect(
        'SELECT deleted_at FROM supplier_product_prices WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).getSingle();
      expect(durablePrice.read<String>('deleted_at'), isNotEmpty);
      final deleteEvent = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT operation, payload_json FROM sync_events
        WHERE entity_type = 'supplier_product_price' AND entity_id = ?
        ORDER BY sequence DESC LIMIT 1
        ''',
        variables: const <Variable<Object>>[Variable<String>(priceId)],
      ).getSingle();
      expect(deleteEvent.read<String>('operation'), 'delete');
      expect(deleteEvent.read<String>('payload_json'), contains(priceId));
      expect(
        store.commerce.supplierProductPricesForProduct(productId)
            .where((item) => !item.isDeleted),
        isEmpty,
      );
    },
  );
}
