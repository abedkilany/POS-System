import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/products/products_page.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W2-PRD-024-C-01 overlapping product forms keep both quick-grid slots',
    (tester) async {
      final AppStore store = await support.readyPhase5SqliteStore();
      const quickPagesKey = 'sale_quick_product_pages_v1';
      await LocalDatabaseService.setString(quickPagesKey, '[]');
      const delegates = <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ];
      const supportedLocales = <Locale>[Locale('en'), Locale('ar')];
      Widget page(Key key) => MaterialApp(
            key: key,
            locale: const Locale('en'),
            localizationsDelegates: delegates,
            supportedLocales: supportedLocales,
            home: ProductsPage(store: store),
          );
      await tester.pumpWidget(
        MaterialApp(
          home: Row(
            children: <Widget>[
              Expanded(child: page(const ValueKey<String>('first-products-app'))),
              Expanded(child: page(const ValueKey<String>('second-products-app'))),
            ],
          ),
        ),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final firstApp = find.byKey(const ValueKey<String>('first-products-app'));
      final secondApp = find.byKey(const ValueKey<String>('second-products-app'));
      final firstAddButton = find.descendant(
        of: firstApp,
        matching: find.text('Add product'),
      );
      final secondAddButton = find.descendant(
        of: secondApp,
        matching: find.text('Add product'),
      );
      expect(firstAddButton, findsOneWidget);
      expect(secondAddButton, findsOneWidget);
      await tester.tap(firstAddButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(secondAddButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final firstDialog = find.descendant(
        of: firstApp,
        matching: find.byType(AlertDialog),
      );
      final secondDialog = find.descendant(
        of: secondApp,
        matching: find.byType(AlertDialog),
      );
      expect(firstDialog, findsOneWidget);
      expect(secondDialog, findsOneWidget);

      Finder field(Finder dialog, String label) => find.descendant(
            of: dialog,
            matching: find.byWidgetPredicate(
              (widget) =>
                  widget is TextFormField &&
                  (widget.decoration.labelText ?? '').startsWith(label),
            ),
          );

      await tester.enterText(field(firstDialog, 'Barcode'), 'W2-QC-001');
      await tester.enterText(field(firstDialog, 'Product name'), 'Concurrent Quick One');
      await tester.enterText(field(firstDialog, 'Retail price'), '12');
      await tester.enterText(field(firstDialog, 'Reference cost'), '4');
      await tester.tap(find.descendant(
        of: firstDialog,
        matching: find.text('Add to quick products'),
      ));
      await tester.enterText(field(secondDialog, 'Barcode'), 'W2-QC-002');
      await tester.enterText(field(secondDialog, 'Product name'), 'Concurrent Quick Two');
      await tester.enterText(field(secondDialog, 'Retail price'), '15');
      await tester.enterText(field(secondDialog, 'Reference cost'), '5');
      await tester.tap(find.descendant(
        of: secondDialog,
        matching: find.text('Add to quick products'),
      ));
      await tester.tap(find.descendant(of: firstDialog, matching: find.text('Save')));
      await tester.tap(find.descendant(of: secondDialog, matching: find.text('Save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final firstProduct = store.catalog.products.singleWhere(
        (product) => product.code == 'W2-QC-001',
      );
      final secondProduct = store.catalog.products.singleWhere(
        (product) => product.code == 'W2-QC-002',
      );
      final database = SqliteMigrationManager.database!;
      final storedRow = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(quickPagesKey)],
      ).getSingle();
      final storedPages = jsonDecode(storedRow.read<String>('value')) as List;
      final slots = (storedPages.single as Map<String, dynamic>)['slots'] as List;
      final productIds = slots
          .whereType<Map>()
          .map((slot) => slot['productId'])
          .whereType<String>()
          .toSet();
      expect(productIds, containsAll(<String>[firstProduct.id, secondProduct.id]));
      final mirroredRow = await database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: <Variable<Object>>[Variable<String>(quickPagesKey)],
      ).getSingle();
      expect(jsonDecode(mirroredRow.read<String>('value')), storedPages);
    },
  );
}
