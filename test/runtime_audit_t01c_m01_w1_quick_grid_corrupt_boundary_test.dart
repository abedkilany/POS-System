import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _salesApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: Scaffold(body: SalesPage(store: store)),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'SAL-014.invalid_boundary cancel restores quick-grid page snapshot',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-sal014-cancel-product',
          code: 'M01-W1-SAL014-CANCEL',
          name: 'M01 W1 Cancel Grid Product',
          stock: 4,
          price: 9,
          cost: 3,
        ),
      );
      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));

      await tester.tap(find.text(tr.text('edit_layout')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ActionChip, tr.text('page')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('${tr.text('page')} 2'), findsOneWidget);

      await tester.tap(find.widgetWithText(TextButton, tr.text('cancel')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(find.text('${tr.text('page')} 2'), findsNothing);
      final saved = jsonDecode(
        LocalDatabaseService.getString('sale_quick_product_pages_v1')!,
      ) as List<dynamic>;
      expect(saved, hasLength(1));
      final page = saved.single as Map<String, dynamic>;
      expect(page['name'], tr.text('favorites'));
      expect(page['slots'], hasLength(12));
    },
  );

  testWidgets(
    'SAL-014.invalid_boundary malformed quick-grid storage falls back safely',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const productId = 'm01-w1-sal014-corrupt-grid-product';
      const productName = 'M01 W1 Corrupt Grid Product';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'M01-W1-SAL014-CORRUPT',
          name: productName,
          stock: 7,
          price: 11,
          cost: 4,
        ),
      );
      final database = SqliteMigrationManager.database!;
      await LocalDatabaseService.setString('sale_quick_product_pages_v1', '{');

      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      // A malformed saved page list must not block the owner route from
      // rendering an active catalog product or create a sale as a side effect.
      expect(find.text(productName), findsWidgets);
      final sales = await database.customSelect(
        '''SELECT COUNT(*) AS count FROM sales s
           JOIN sale_items si ON si.sale_id = s.id
           WHERE si.product_id = ?''',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
        ],
      ).getSingle();
      expect(sales.read<int>('count'), 0);
      final inventory = await database.customSelect(
        'SELECT COALESCE(SUM(quantity), 0) AS quantity '
        'FROM warehouse_inventory WHERE product_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(productId),
        ],
      ).getSingle();
      expect(inventory.read<double>('quantity'), 7);
    },
  );
}
