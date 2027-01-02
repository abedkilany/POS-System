import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/products/products_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-R17-PRD024-FA-01 quick-grid form failure preserves preimages and retries once',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      const productId = 'r17-prd024-product';
      const key = 'sale_quick_product_pages_v1';
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: productId,
          code: 'R17-PRD024',
          name: 'R17 Product',
          stock: 0,
        ),
      );

      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      await LocalDatabaseService.setString(
        key,
        jsonEncode(<String, Object?>{
          'version': 2,
          'revision': 7,
          'pages': <Object?>[
            <String, Object?>{
              'name': 'Page 1',
              'slots': List<Map<String, Object?>>.generate(
                12,
                (_) => <String, Object?>{
                  'productId': null,
                  'shortName': null,
                },
              ),
            },
          ],
        }),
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
          home: Scaffold(body: ProductsPage(store: store)),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(
        tester.element(find.byType(ProductsPage)),
      );
      final db = SqliteMigrationManager.database!;

      Future<Map<String, List<Map<String, dynamic>>>> snapshot() async {
        final result = <String, List<Map<String, dynamic>>>{};
        for (final table in <String>[
          'products',
          'settings',
          'local_key_values',
          'pending_sync_changes',
          'sync_events',
          'sync_queue',
        ]) {
          final rows = await db.customSelect('SELECT * FROM $table').get();
          final values = rows.map((row) => row.data).toList()
            ..sort((a, b) => a.toString().compareTo(b.toString()));
          result[table] = values;
        }
        return result;
      }

      final before = await snapshot();
      final gridBefore = LocalDatabaseService.getString(key);
      final productBefore = store.catalog.productById(productId)!.toJson();
      expect(gridBefore, isNotNull);
      expect(store.catalog.productById(productId), isNotNull);

      await db.customStatement('''
        CREATE TEMP TRIGGER r17_fail_quick_grid_preference
        BEFORE INSERT ON settings
        WHEN NEW.key = '$key'
        BEGIN
          SELECT RAISE(ABORT, 'injected R17 quick-grid preference failure');
        END
      ''');
      try {
        await tester.tap(find.byTooltip(tr.text('edit')).first);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        final quickToggle = find.widgetWithText(
          SwitchListTile,
          tr.text('add_to_quick_products'),
        );
        await tester.ensureVisible(quickToggle);
        await tester.tap(quickToggle);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
        await tester.ensureVisible(find.text(tr.text('save')));
        await tester.tap(find.text(tr.text('save')).last);
        await tester.pumpAndSettle(const Duration(milliseconds: 100));
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS r17_fail_quick_grid_preference',
        );
      }

      expect(await snapshot(), before);
      expect(LocalDatabaseService.getString(key), gridBefore);
      expect(store.catalog.productById(productId)?.toJson(), productBefore);
      expect(
        find.textContaining('injected R17 quick-grid preference failure'),
        findsOneWidget,
      );
      expect(find.text('R17 Product'), findsWidgets);

      // Retry the same product update and quick-grid assignment through the
      // ProductsPage form after removing the injected storage failure.
      await tester.tap(find.byTooltip(tr.text('edit')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final retryToggle = find.widgetWithText(
        SwitchListTile,
        tr.text('add_to_quick_products'),
      );
      await tester.ensureVisible(retryToggle);
      await tester.tap(retryToggle);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.ensureVisible(find.text(tr.text('save')));
      await tester.tap(find.text(tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final gridAfter = LocalDatabaseService.getString(key)!;
      final persistedGrid = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(persistedGrid.read<String>('value'), gridAfter);
      final decoded = jsonDecode(gridAfter) as Map<String, dynamic>;
      expect(decoded['version'], 2);
      expect(decoded['revision'], 8);
      final pages = decoded['pages'] as List<dynamic>;
      final slots = (pages.single as Map<String, dynamic>)['slots'] as List;
      expect(
        slots.where(
          (slot) =>
              slot is Map && slot['productId'] == productId,
        ),
        hasLength(1),
      );
      expect(store.catalog.productById(productId), isNotNull);
    },
  );
}
