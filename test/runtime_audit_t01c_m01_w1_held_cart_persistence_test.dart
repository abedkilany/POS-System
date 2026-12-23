import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapHeldCartPage(Widget child) => MaterialApp(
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

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'holding a sale cart persists its item and empties the active cart',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.catalog.addOrUpdateProduct(
          support.phase5Product(
            id: 'm01-w1-held-cart-product',
            code: 'M01-W1-HOLD',
            name: 'M01 W1 held cart probe',
            stock: 7,
            price: 18,
            cost: 6,
          ).copyWith(barcode: '211444000009'),
        );
        return ready;
      }))!;

      final originalDatabase = SqliteMigrationManager.database!;
      final initialSalesCount = store.commerce.sales.length;
      final initialStock = store.catalog.productById(
        'm01-w1-held-cart-product',
      )!.stock;

      await tester.pumpWidget(_wrapHeldCartPage(SalesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));
      final scanner = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == tr.text('scan_barcode'),
      );
      expect(scanner, findsOneWidget);
      await tester.enterText(scanner, '211444000009');
      await tester.runAsync(
        () => tester.testTextInput.receiveAction(TextInputAction.done),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final hold = find.ancestor(
        of: find.text(tr.text('hold')),
        matching: find.byWidgetPredicate((widget) => widget is TextButton),
      );
      expect(hold, findsOneWidget);

      await tester.tap(hold);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final dialog = find.byType(AlertDialog);
      final name = find.descendant(of: dialog, matching: find.byType(TextField));
      expect(name, findsOneWidget);
      await tester.enterText(name, 'M01 W1 evening cart');
      final confirm = find.descendant(
        of: dialog,
        matching: find.widgetWithText(FilledButton, tr.text('hold')),
      );
      await tester.runAsync(() => tester.tap(confirm));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final serialized = await tester.runAsync(() async {
        final row = await SqliteMigrationManager.database!.customSelect(
          "SELECT value FROM settings WHERE key = 'sale_held_carts_v1'",
        ).getSingle();
        return row.read<String>('value');
      });
      final carts = jsonDecode(serialized!) as List<dynamic>;
      expect(carts, hasLength(1));
      final cart = Map<String, dynamic>.from(carts.single as Map);
      expect(cart['name'], 'M01 W1 evening cart');
      final items = cart['items'] as List<dynamic>;
      expect(items, hasLength(1));
      final item = Map<String, dynamic>.from(items.single as Map);
      expect(item['productId'], 'm01-w1-held-cart-product');
      expect(item['productName'], 'M01 W1 held cart probe');
      expect(item['quantity'], 1);
      expect(item['saleUnit'], isA<Map<String, dynamic>>());
      expect((item['saleUnit'] as Map)['id'], item['saleUnitId']);
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      expect(store.catalog.productById('m01-w1-held-cart-product')!.stock,
          initialStock);
      expect(store.commerce.sales, hasLength(initialSalesCount));
      expect(tester.takeException(), isNull);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await support.shutdownPhase5SqliteStoreForTesting();
      await LocalDatabaseService.initialize();
      final reopenedDatabase = SqliteMigrationManager.database!;
      expect(identical(reopenedDatabase, originalDatabase), isFalse);
      final reopenedStore = AppStore();
      await reopenedStore.runtime.initialize();
      expect(await reopenedStore.security.login('owner', 'OwnerPass123'), isTrue);
      await reopenedStore.runtime.ensureHeavyDataLoaded(failOnError: true);
      await tester.pumpWidget(
        _wrapHeldCartPage(SalesPage(store: reopenedStore)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedTr =
          AppLocalizations.of(tester.element(find.byType(SalesPage)));
      expect(find.text('${reopenedTr.text('items')}: 0'), findsOneWidget);
      expect(
        find.widgetWithText(TextButton, '${reopenedTr.text('restore')} (1)'),
        findsOneWidget,
      );
      final reopenedRaw =
          LocalDatabaseService.getString('sale_held_carts_v1');
      expect(reopenedRaw, isNotNull);
      final reopenedCarts = jsonDecode(reopenedRaw!) as List<dynamic>;
      expect(reopenedCarts, hasLength(1));
      final reopenedCart =
          Map<String, dynamic>.from(reopenedCarts.single as Map);
      expect(reopenedCart['name'], 'M01 W1 evening cart');
      final reopenedItems = reopenedCart['items'] as List<dynamic>;
      expect(reopenedItems, hasLength(1));
      final reopenedItem =
          Map<String, dynamic>.from(reopenedItems.single as Map);
      expect(reopenedItem['productId'], 'm01-w1-held-cart-product');
      expect(reopenedItem['productName'], 'M01 W1 held cart probe');
      expect(reopenedItem['quantity'], 1);
      expect(reopenedItem['saleUnitId'], item['saleUnitId']);
      expect(jsonEncode(reopenedItem['saleUnit']), jsonEncode(item['saleUnit']));
      expect(reopenedStore.catalog.productById('m01-w1-held-cart-product')!.stock,
          initialStock);
      expect(reopenedStore.commerce.sales, hasLength(initialSalesCount));
      final reopenDialog =
          find.widgetWithText(TextButton, '${reopenedTr.text('restore')} (1)');
      await tester.tap(reopenDialog);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('M01 W1 evening cart'), findsOneWidget);
      await reopenedStore.runtime.prepareForShutdown();
      reopenedStore.dispose();
    },
  );
}
