import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/products/products_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W3-PRD-024-C-01 concurrent product forms retain both quick-grid additions',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const firstId = 'm02-w3-quick-grid-race-a';
      const secondId = 'm02-w3-quick-grid-race-b';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: firstId,
          code: 'M02-W3-QGR-A',
          name: 'M02 W3 Grid Race A',
          stock: 0,
        ),
      );
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: secondId,
          code: 'M02-W3-QGR-B',
          name: 'M02 W3 Grid Race B',
          stock: 0,
        ),
      );

      Widget productsNavigator() => SizedBox(
            width: 740,
            child: Navigator(
              onGenerateRoute: (_) => MaterialPageRoute<void>(
                builder: (_) => ProductsPage(store: store),
              ),
            ),
          );
      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
          home: Scaffold(
            body: Row(
              children: <Widget>[productsNavigator(), productsNavigator()],
            ),
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(ProductsPage).first),
      );
      final editButtons = find.byTooltip(tr.text('edit'));
      expect(editButtons, findsNWidgets(4));
      await tester.tap(editButtons.at(0));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(editButtons.at(3));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final quickProductSwitches = find.widgetWithText(
        SwitchListTile,
        tr.text('add_to_quick_products'),
      );
      expect(quickProductSwitches, findsNWidgets(2));
      await tester.ensureVisible(quickProductSwitches.at(0));
      await tester.tap(quickProductSwitches.at(0));
      await tester.pump(const Duration(milliseconds: 20));
      await tester.ensureVisible(quickProductSwitches.at(1));
      await tester.tap(quickProductSwitches.at(1));
      await tester.pump(const Duration(milliseconds: 20));

      // Dispatch both form submissions in one event turn so both save
      // continuations are outstanding before either test-side pump runs.
      final saveButtons = find.widgetWithText(FilledButton, tr.text('save'));
      expect(saveButtons, findsNWidgets(2));
      final firstSave =
          tester.widget<FilledButton>(saveButtons.at(0)).onPressed!;
      final secondSave =
          tester.widget<FilledButton>(saveButtons.at(1)).onPressed!;
      firstSave();
      secondSave();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      const storageKey = 'sale_quick_product_pages_v1';
      final rows = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(storageKey)],
      ).get();
      expect(rows, hasLength(1));
      final pages = jsonDecode(rows.single.read<String>('value')) as List;
      final slots = (pages.single as Map)['slots'] as List;
      final productIds = slots
          .whereType<Map>()
          .map((slot) => slot['productId'])
          .whereType<String>()
          .toSet();
      expect(productIds, containsAll(<String>{firstId, secondId}));

      final mirror = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(storageKey)],
      ).getSingle();
      expect(jsonDecode(mirror.read<String>('value')), pages);
    },
  );
}
