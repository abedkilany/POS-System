import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';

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
    'AUD-T01C-M02-W2-PRD-002-PH-01 product editor writes the exact SQLite row',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const productId = 'w2-prd-002-physical';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'W2-PRD-002',
          name: 'Before editor save',
          stock: 0,
          price: 12,
          cost: 4,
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
      expect(find.text('Before editor save'), findsOneWidget);
      await tester.tap(find.byIcon(Icons.edit_outlined).first);
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      final nameField = find.byWidgetPredicate(
        (widget) => widget is TextFormField &&
            widget.decoration?.labelText == '${tr.text('product_name')} *',
      );
      expect(nameField, findsOneWidget);
      await tester.enterText(nameField, 'After editor save');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      final persistedProduct = await SqliteMigrationManager.database!
          .customSelect(
        "SELECT id, code, name FROM products "
        "WHERE id = ? AND deleted_at = ''",
        variables: const <Variable<Object>>[
          Variable<String>(productId),
        ],
      ).getSingle();
      expect(persistedProduct.read<String>('id'), productId);
      expect(persistedProduct.read<String>('code'), 'W2-PRD-002');
      expect(persistedProduct.read<String>('name'), 'After editor save');
    },
  );
}
