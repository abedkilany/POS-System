import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _expenseApp(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: ExpensesPage(store: store)),
    );

Future<void> _openExpenseForm(
  WidgetTester tester,
  AppLocalizations tr,
) async {
  await tester.tap(find.widgetWithText(FilledButton, tr.text('add_expense')));
  await tester.pumpAndSettle();
}

Future<void> _renameItem(
  WidgetTester tester,
  AppLocalizations tr, {
  required String oldName,
  required String newName,
}) async {
  final row = find.widgetWithText(ListTile, oldName);
  await tester.tap(
    find.descendant(of: row, matching: find.byTooltip(tr.text('edit'))),
  );
  await tester.pumpAndSettle();
  final name = find.byWidgetPredicate(
    (widget) =>
        widget is TextFormField &&
        widget.decoration?.labelText == tr.text('english_name'),
  );
  await tester.enterText(name, newName);
  await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
  await tester.pumpAndSettle();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'EXP-014.failure_atomicity category rename stays visible after durable write fails',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final before = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_categories_master_v1'),
        ],
      ).getSingleOrNull();
      await db.customStatement('''
        CREATE TRIGGER m01_w1_reject_category_edit_insert
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_categories_master_v1'
        BEGIN SELECT RAISE(ABORT, 'M01 W1 category edit failure'); END
        ''');
      await db.customStatement('''
        CREATE TRIGGER m01_w1_reject_category_edit_update
        BEFORE UPDATE ON settings
        WHEN NEW.key = 'expense_categories_master_v1'
        BEGIN SELECT RAISE(ABORT, 'M01 W1 category edit failure'); END
        ''');
      addTearDown(() async {
        await db.customStatement(
            'DROP TRIGGER IF EXISTS m01_w1_reject_category_edit_insert');
        await db.customStatement(
            'DROP TRIGGER IF EXISTS m01_w1_reject_category_edit_update');
      });

      await tester.pumpWidget(_expenseApp(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await _openExpenseForm(tester, tr);
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pumpAndSettle();
      await _renameItem(tester, tr,
          oldName: 'Utilities', newName: 'Utilities W1 Failed Edit');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle();
      final error = tester.takeException();

      final persisted = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_categories_master_v1'),
        ],
      ).getSingleOrNull();
      final persistedCategoryValue = persisted?.read<String>('value');
      final persistedCategoryNames = persistedCategoryValue == null
          ? const <String>{}
          : (jsonDecode(persistedCategoryValue) as List)
              .whereType<Map>()
              .map((item) => item['en']?.toString() ?? '')
              .toSet();
      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();
      expect(error, isNotNull);
      expect(persisted?.read<String>('value'), before?.read<String>('value'));
      expect(persistedCategoryNames, isNot(contains('Utilities W1 Failed Edit')));
      expect(find.text('Utilities W1 Failed Edit'), findsOneWidget);
    },
  );

  testWidgets(
    'EXP-017.failure_atomicity type rename stays visible after durable write fails',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final before = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingleOrNull();
      await db.customStatement('''
        CREATE TRIGGER m01_w1_reject_type_edit_insert
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN SELECT RAISE(ABORT, 'M01 W1 type edit failure'); END
        ''');
      await db.customStatement('''
        CREATE TRIGGER m01_w1_reject_type_edit_update
        BEFORE UPDATE ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN SELECT RAISE(ABORT, 'M01 W1 type edit failure'); END
        ''');
      addTearDown(() async {
        await db.customStatement(
            'DROP TRIGGER IF EXISTS m01_w1_reject_type_edit_insert');
        await db.customStatement(
            'DROP TRIGGER IF EXISTS m01_w1_reject_type_edit_update');
      });

      await tester.pumpWidget(_expenseApp(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await _openExpenseForm(tester, tr);
      final category = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('expense_category'),
      );
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Office').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle();
      await _renameItem(tester, tr,
          oldName: 'Rent', newName: 'Rent W1 Failed Edit');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle();
      final error = tester.takeException();

      final persisted = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingleOrNull();
      final persistedTypeValue = persisted?.read<String>('value');
      final persistedTypes = persistedTypeValue == null
          ? const <String, dynamic>{}
          : jsonDecode(persistedTypeValue) as Map<String, dynamic>;
      final persistedOfficeNames =
          (persistedTypes['Office'] as List<dynamic>? ?? const <dynamic>[])
              .whereType<Map>()
              .map((item) => item['en']?.toString() ?? '')
              .toSet();
      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();
      expect(error, isNotNull);
      expect(persisted?.read<String>('value'), before?.read<String>('value'));
      expect(persistedOfficeNames, isNot(contains('Rent W1 Failed Edit')));
      expect(find.text('Rent W1 Failed Edit'), findsOneWidget);
    },
  );

  testWidgets(
    'EXP-017.cross_module renamed expense type is consumed by an expense record',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await tester.pumpWidget(_expenseApp(store));
      await tester.pumpAndSettle();
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await _openExpenseForm(tester, tr);
      final category = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('expense_category'),
      );
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Office').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle();
      await _renameItem(tester, tr,
          oldName: 'Rent', newName: 'Rent W1 Cross Module');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle();
      final type = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('expense_type'),
      );
      await tester.tap(type);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Rent W1 Cross Module').last);
      await tester.pumpAndSettle();
      final amount = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('amount'),
      );
      await tester.enterText(amount, '12.50');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT title, category, amount FROM expenses WHERE title = ?',
        variables: const <Variable<Object>>[
          Variable<String>('Rent W1 Cross Module'),
        ],
      ).getSingle();
      expect(persisted.read<String>('title'), 'Rent W1 Cross Module');
      expect(persisted.read<String>('category'), 'Office');
      expect(persisted.read<double>('amount'), 12.5);
      final typeSetting = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingle();
      final types =
          jsonDecode(typeSetting.read<String>('value')) as Map<String, dynamic>;
      expect(
        (types['Office'] as List)
            .whereType<Map>()
            .map((item) => item['en']),
        contains('Rent W1 Cross Module'),
      );
    },
  );
}
