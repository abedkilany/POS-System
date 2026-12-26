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
    'SAL-014.physical_reads_writes saved layout is present in SQLite',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1100);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.catalog.addOrUpdateProduct(
        support.phase5Product(
          id: 'm01-w1-sal014-persist-product',
          code: 'M01-W1-SAL014-PERSIST',
          name: 'M01 W1 Persisted Grid Product',
          stock: 3,
          price: 10,
          cost: 4,
        ),
      );
      final database = SqliteMigrationManager.database!;
      await tester.pumpWidget(_salesApp(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(SalesPage)));

      await tester.tap(find.text(tr.text('edit_layout')).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(ActionChip, tr.text('page')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await LocalDatabaseService.flushPendingWrites();

      expect(find.text('${tr.text('page')} 2'), findsOneWidget);
      final persisted = await database.customSelect(
        'SELECT value FROM local_key_values WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('sale_quick_product_pages_v1'),
        ],
      ).getSingle();
      final pages = jsonDecode(persisted.read<String>('value')) as List<dynamic>;
      expect(pages, hasLength(2));
      expect((pages[0] as Map<String, dynamic>)['slots'], hasLength(12));
      expect((pages[1] as Map<String, dynamic>)['name'], '${tr.text('page')} 2');
      expect((pages[1] as Map<String, dynamic>)['slots'], hasLength(12));
    },
  );
}
