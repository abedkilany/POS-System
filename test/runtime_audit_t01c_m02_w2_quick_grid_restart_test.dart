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

Future<void> _reopenValidatedSqlite() async {
  final status =
      await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  expect(status.sqliteFoundationReady, isTrue);
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M02-W2-PRD-023-R-01 product quick-grid slot survives SQLite and AppStore reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      const key = 'sale_quick_product_pages_v1';
      final store = await support.readyPhase5SqliteStore();

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: ProductsPage(store: store),
      ));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ProductsPage)));
      await tester.tap(find.text(tr.text('add_product')));
      await tester.pumpAndSettle();

      Finder field(String label) => find.byWidgetPredicate(
            (widget) =>
                widget is TextFormField &&
                (widget.decoration?.labelText ?? '').startsWith(label),
          );
      await tester.enterText(field(tr.text('barcode')), 'W2-PRD-023-BC');
      await tester.enterText(field(tr.text('product_name')), 'Reopen Quick Product');
      await tester.enterText(field(tr.text('retail_price')), '12');
      await tester.enterText(field(tr.text('reference_cost')), '4');
      await tester.tap(find.text(tr.text('add_to_quick_products')));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle();

      final beforeRestartRow = await SqliteMigrationManager.database!
          .customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      final beforeRestartPages =
          jsonDecode(beforeRestartRow.read<String>('value')) as List<dynamic>;
      final addedSlot = (beforeRestartPages.single as Map<String, dynamic>)[
          'slots'] as List<dynamic>;
      final quickEntry = addedSlot
          .cast<Map<String, dynamic>>()
          .singleWhere((slot) => slot['shortName'] == 'Reopen Quick P');
      final productId = quickEntry['productId'] as String;

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle();
      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final restarted = AppStore();
      addTearDown(() async {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      });
      await restarted.runtime.initialize(hydrateHeavyData: false);
      await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);

      expect(restarted.catalog.productById(productId)?.name,
          'Reopen Quick Product');
      final durableSettings = await SqliteMigrationManager.database!
          .customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      final durableMirror = await SqliteMigrationManager.database!
          .customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[Variable<String>(key)],
      ).getSingle();
      expect(durableSettings.read<String>('value'),
          durableMirror.read<String>('value'));
      final reloadedPages =
          jsonDecode(LocalDatabaseService.getString(key)!) as List<dynamic>;
      final reloadedSlots =
          (reloadedPages.single as Map<String, dynamic>)['slots'] as List<dynamic>;
      expect(
        reloadedSlots.cast<Map<String, dynamic>>().any(
              (slot) =>
                  slot['productId'] == productId &&
                  slot['shortName'] == 'Reopen Quick P',
            ),
        isTrue,
      );
    },
  );
}
