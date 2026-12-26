import 'dart:convert';

import 'package:drift/drift.dart';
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
    'EXP-014.failure_atomicity failed category edit persists only the category key',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final beforeTypes = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingleOrNull();
      final originalTypes = beforeTypes?.read<String>('value');
      await database.customStatement('''
        CREATE TRIGGER m01_w1_reject_category_edit_types_insert
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected category type-map failure');
        END
        ''');
      await database.customStatement('''
        CREATE TRIGGER m01_w1_reject_category_edit_types_update
        BEFORE UPDATE ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected category type-map failure');
        END
        ''');
      addTearDown(() async {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_reject_category_edit_types_insert',
        );
        await database.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_reject_category_edit_types_update',
        );
      });

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Scaffold(body: ExpensesPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('add_expense')),
      );
      await tester.pumpAndSettle();
      final category = find.byType(DropdownButtonFormField<String>).first;
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Office').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pumpAndSettle();

      final officeRow = find.widgetWithText(ListTile, 'Office');
      await tester.tap(
        find.descendant(
          of: officeRow,
          matching: find.byTooltip(tr.text('edit')),
        ),
      );
      await tester.pumpAndSettle();
      final englishName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      await tester.enterText(englishName, 'M01 W1 Office Failed Edit');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle();
      final writeError = tester.takeException();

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
      final categoryValue = afterCategories?.read<String>('value');
      final durableCategories = categoryValue == null
          ? const <dynamic>[]
          : jsonDecode(categoryValue) as List<dynamic>;

      expect(writeError, isNotNull);
      expect(
        durableCategories.whereType<Map>().map((item) => item['en']),
        contains('M01 W1 Office Failed Edit'),
      );
      expect(afterTypes?.read<String>('value'), originalTypes);
    },
  );
}
