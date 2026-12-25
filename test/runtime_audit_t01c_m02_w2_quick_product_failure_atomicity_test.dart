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
import 'package:ventio/models/catalog_item.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W2-PRD-024-FA-01 quick-grid mirror failure leaves scalar stores split',
    (tester) async {
      final AppStore store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateUnit(
        CatalogItem(id: 'w2-quick-unit', nameEn: 'Piece', nameAr: ''),
      );
      const key = 'sale_quick_product_pages_v1';
      final oldPages = <Map<String, Object?>>[
        <String, Object?>{
          'name': 'Page 1',
          'slots': List<Map<String, Object?>>.generate(
            12,
            (_) => <String, Object?>{'productId': null, 'shortName': null},
          ),
        },
      ];
      final oldJson = jsonEncode(oldPages);
      await LocalDatabaseService.setString(key, oldJson);
      final db = SqliteMigrationManager.database!;
      await db.customStatement('''
        CREATE TRIGGER w2_reject_quick_page_mirror
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = 'sale_quick_product_pages_v1'
        BEGIN
          SELECT RAISE(ABORT, 'injected quick-page mirror failure');
        END
      ''');

      await tester.pumpWidget(
        MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en'), Locale('ar')],
          home: ProductsPage(store: store),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Add product'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      Finder field(String label) => find.byWidgetPredicate(
            (widget) =>
                widget is TextFormField &&
                (widget.decoration.labelText ?? '').startsWith(label),
          );

      await tester.enterText(field('Barcode'), 'W2-QUICK-FAIL');
      await tester.enterText(field('Product name'), 'Quick Failure Product');
      await tester.enterText(field('Retail price'), '12');
      await tester.enterText(field('Reference cost'), '4');
      await tester.tap(find.text('Add to quick products'));
      await tester.tap(find.text('Save'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final storedSettings = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      final persistedQuickPages =
          jsonDecode(storedSettings.read<String>('value')) as List<dynamic>;
      expect(
        (persistedQuickPages.single as Map<String, dynamic>)['slots'],
        contains(
          isA<Map<String, dynamic>>().having(
            (slot) => slot['shortName'],
            'quick product label',
            'Quick Failure Pr',
          ),
        ),
      );
      final mirrored = await db.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(mirrored.read<String>('value'), oldJson);
      expect(LocalDatabaseService.getString(key), oldJson);
    },
  );
}
