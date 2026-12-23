import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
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
      expect(find.text('${tr.text('items')}: 0'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
