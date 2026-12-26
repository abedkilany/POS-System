import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/expenses/expenses_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'EXP-014.failure_atomicity failed category rename leaves UI ahead of SQLite',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final beforeCategories = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_categories_master_v1'),
        ],
      ).getSingleOrNull();
      final beforeTypes = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingleOrNull();
      final originalCategories = beforeCategories?.read<String>('value');
      final originalTypes = beforeTypes?.read<String>('value');
      await database.customStatement('''
        CREATE TRIGGER m01_w1_reject_expense_category_rename_insert
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_categories_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected expense category rename failure');
        END
        ''');
      await database.customStatement('''
        CREATE TRIGGER m01_w1_reject_expense_category_rename
        BEFORE UPDATE ON settings
        WHEN NEW.key = 'expense_categories_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected expense category rename failure');
        END
        ''');
      addTearDown(() async {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_reject_expense_category_rename_insert',
        );
        await database.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_reject_expense_category_rename',
        );
      });

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(body: ExpensesPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('add_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final utilities = find.text('Utilities').first;
      final utilitiesRow = find.ancestor(
        of: utilities,
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(of: utilitiesRow, matching: find.byTooltip(tr.text('edit'))),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final englishName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      await tester.enterText(englishName, 'M01 W1 Utilities Renamed');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final saveError = tester.takeException();

      final afterCategories = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_categories_master_v1'),
        ],
      ).getSingleOrNull();
      final afterTypes = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingleOrNull();
      final persistedCategories = afterCategories?.read<String>('value');
      final persistedTypes = afterTypes?.read<String>('value');
      final persistedRows = persistedCategories == null
          ? const <Object?>[]
          : jsonDecode(persistedCategories) as List;

      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(saveError, isNotNull);
      expect(persistedCategories, originalCategories);
      expect(persistedTypes, originalTypes);
      expect(
        persistedRows.whereType<Map>().map((row) => row['en']),
        isNot(contains('M01 W1 Utilities Renamed')),
      );
      expect(find.text('M01 W1 Utilities Renamed'), findsOneWidget);
    },
  );
}
