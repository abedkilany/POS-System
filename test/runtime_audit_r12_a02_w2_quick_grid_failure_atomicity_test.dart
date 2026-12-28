import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/products/products_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-R12-A02-W2-PRD024-FA-01 failed quick-grid write leaves the durable assignment preimage intact',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      final product = support.phase5Product(
        id: 'r12-quick-grid-failure-product',
        code: 'R12-QUICK-GRID-FAILURE',
        name: 'R12 quick-grid failure product',
        stock: 0,
      );
      await store.catalog.addOrUpdateProduct(product);
      const key = 'sale_quick_product_pages_v1';
      const preimage = '[{"name":"Pinned","slots":[{"productId":null,"shortName":null}]}]';
      await LocalDatabaseService.setString(key, preimage);
      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TEMP TRIGGER r12_quick_grid_write_failure
        BEFORE INSERT ON settings
        WHEN NEW.key = '$key'
        BEGIN SELECT RAISE(ABORT, 'R12 injected quick-grid setting failure'); END
        ''');

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const <Locale>[Locale('en')],
          home: ProductsPage(store: store),
        ),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithIcon(IconButton, Icons.edit_outlined).first);
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      final quickToggle = find.widgetWithText(
        SwitchListTile,
        tr.text('add_to_quick_products'),
      );
      await tester.ensureVisible(quickToggle);
      await tester.tap(quickToggle);
      await tester.ensureVisible(find.text(tr.text('save')));
      await tester.tap(find.text(tr.text('save')));
      await tester.pumpAndSettle();

      expect(find.textContaining('R12 injected quick-grid setting failure'), findsOneWidget);
      expect(LocalDatabaseService.getString(key), preimage);
      final durable = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(durable.read<String>('value'), preimage);
      final slots = (jsonDecode(durable.read<String>('value')) as List<dynamic>)
          .single as Map<String, dynamic>;
      expect(
        (slots['slots'] as List<dynamic>).where((slot) =>
            (slot as Map<String, dynamic>)['productId'] == product.id),
        isEmpty,
      );
      await db.customStatement('DROP TRIGGER r12_quick_grid_write_failure');
    },
  );
}
