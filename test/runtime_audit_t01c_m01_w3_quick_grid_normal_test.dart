import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/sales/sales_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-SAL014-NORMAL
  testWidgets('quick product grid saves a configured product slot',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    await store.catalog.addOrUpdateProduct(
      support.phase5Product(
        id: 'm01-w3-sal014-grid-product',
        code: 'M01-W3-SAL014-GRID',
        name: 'Quick grid configured product',
        stock: 8,
        price: 21,
        cost: 7,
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
    final quickGrid = find.ancestor(
      of: find.text(tr.text('quick_product_grid')),
      matching: find.byType(Card),
    );
    expect(quickGrid, findsOneWidget);
    await tester.tap(find.descendant(
      of: quickGrid,
      matching: find.text(tr.text('edit_layout')),
    ));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final emptySlot = find.descendant(
      of: quickGrid,
      matching: find.byIcon(Icons.add),
    );
    expect(emptySlot, findsOneWidget);
    await tester.tap(emptySlot);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Quick grid configured product').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final shortName = find.byWidgetPredicate(
      (widget) =>
          widget is TextField &&
          widget.decoration?.labelText == tr.text('short_name'),
    );
    await tester.enterText(shortName, 'Grid Probe');
    await tester.tap(find.text(tr.text('save')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(tr.text('save')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    expect(find.text('Grid Probe'), findsOneWidget);
    final stored = LocalDatabaseService.getString('sale_quick_product_pages_v1');
    expect(stored, isNotNull);
    final pages = (jsonDecode(stored!) as List<dynamic>)
        .whereType<Map<String, dynamic>>()
        .toList(growable: false);
    final slots = pages.first['slots'] as List<dynamic>;
    expect(
      slots.whereType<Map<String, dynamic>>().any((slot) =>
          slot['productId'] == 'm01-w3-sal014-grid-product' &&
          slot['shortName'] == 'Grid Probe'),
      isTrue,
    );
    expect(tester.takeException(), isNull);
  });
}
