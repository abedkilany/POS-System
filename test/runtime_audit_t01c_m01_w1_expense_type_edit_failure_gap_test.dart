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
    'EXP-017.failure_atomicity failed type rename leaves UI ahead of SQLite',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final before = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingleOrNull();
      final originalTypes = before?.read<String>('value');
      await database.customStatement('''
        CREATE TRIGGER m01_w1_reject_expense_type_rename_insert
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected expense type rename failure');
        END
        ''');
      await database.customStatement('''
        CREATE TRIGGER m01_w1_reject_expense_type_rename_update
        BEFORE UPDATE ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected expense type rename failure');
        END
        ''');
      addTearDown(() async {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_reject_expense_type_rename_insert',
        );
        await database.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_reject_expense_type_rename_update',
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
      final category = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('expense_category'),
      );
      await tester.tap(category);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.textContaining('Office').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final stationery = find.text('Stationery').first;
      final stationeryRow = find.ancestor(
        of: stationery,
        matching: find.byType(ListTile),
      );
      await tester.tap(
        find.descendant(of: stationeryRow, matching: find.byTooltip(tr.text('edit'))),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final englishName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      await tester.enterText(englishName, 'M01 W1 Stationery Renamed');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final saveError = tester.takeException();

      final after = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingleOrNull();
      final persistedTypes = after?.read<String>('value');
      final decoded = persistedTypes == null
          ? const <String, dynamic>{}
          : jsonDecode(persistedTypes) as Map<String, dynamic>;
      final officeTypes = decoded['Office'] as List<dynamic>? ?? const [];

      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(saveError, isNotNull);
      expect(persistedTypes, originalTypes);
      expect(
        officeTypes.whereType<Map>().map((item) => item['en']),
        isNot(contains('M01 W1 Stationery Renamed')),
      );
      expect(find.text('M01 W1 Stationery Renamed'), findsOneWidget);
    },
  );
}
