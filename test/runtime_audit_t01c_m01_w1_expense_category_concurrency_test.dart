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

MaterialApp _expenseApp(AppStore store) => MaterialApp(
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

Future<void> _renameCatalogItem(
  WidgetTester tester,
  AppLocalizations tr,
  String from,
  String to,
) async {
  final row = find.widgetWithText(ListTile, from);
  await tester.tap(
    find.descendant(of: row, matching: find.byTooltip(tr.text('edit'))),
  );
  await tester.pumpAndSettle();
  final name = find.byWidgetPredicate(
    (widget) =>
        widget is TextFormField &&
        widget.decoration?.labelText == tr.text('english_name'),
  );
  await tester.enterText(name, to);
  await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
  await tester.pumpAndSettle();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'EXP-013.concurrency overlapping category editors lose the first stale write',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await tester.pumpWidget(Row(
        children: <Widget>[
          Expanded(child: _expenseApp(store)),
          Expanded(child: _expenseApp(store)),
        ],
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));

      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('add_expense')).at(0),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('add_expense')).at(1),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')).at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')).at(1));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, tr.text('add')).at(0));
      await tester.pumpAndSettle();
      final firstName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      await tester.enterText(firstName, 'M01 W1 Concurrent Category A');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, tr.text('add')).last);
      await tester.pumpAndSettle();
      final secondName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      await tester.enterText(secondName, 'M01 W1 Concurrent Category B');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')).first);
      await tester.pumpAndSettle();
      final afterFirstCategorySave =
          await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_categories_master_v1'),
        ],
      ).getSingle();
      final firstCategoryNames =
          (jsonDecode(afterFirstCategorySave.read<String>('value')) as List)
              .whereType<Map>()
              .map((item) => item['en']?.toString() ?? '')
              .toSet();
      expect(firstCategoryNames, contains('M01 W1 Concurrent Category A'));
      expect(firstCategoryNames, isNot(contains('M01 W1 Concurrent Category B')));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')).last);
      await tester.pumpAndSettle();

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_categories_master_v1'),
        ],
      ).getSingle();
      final categories = jsonDecode(persisted.read<String>('value')) as List;
      final names = categories
          .whereType<Map>()
          .map((item) => item['en']?.toString() ?? '')
          .toSet();

      expect(names, contains('M01 W1 Concurrent Category B'));
      expect(names, isNot(contains('M01 W1 Concurrent Category A')));
    },
  );

  testWidgets(
    'EXP-016.concurrency overlapping type editors lose the first stale write',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await tester.pumpWidget(Row(
        children: <Widget>[
          Expanded(child: _expenseApp(store)),
          Expanded(child: _expenseApp(store)),
        ],
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));

      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('add_expense')).at(0),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('add_expense')).at(1),
      );
      await tester.pumpAndSettle();
      final categories = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('expense_category'),
      );
      await tester.tap(categories.at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Office').last);
      await tester.pumpAndSettle();
      await tester.tap(categories.at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Office').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')).at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')).at(1));
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, tr.text('add')).at(0));
      await tester.pumpAndSettle();
      final firstName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      await tester.enterText(firstName, 'M01 W1 Concurrent Type A');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(TextButton, tr.text('add')).last);
      await tester.pumpAndSettle();
      final secondName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      await tester.enterText(secondName, 'M01 W1 Concurrent Type B');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();

      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')).first);
      await tester.pumpAndSettle();
      final afterFirstTypeSave =
          await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingle();
      final firstTypes = jsonDecode(afterFirstTypeSave.read<String>('value'))
          as Map<String, dynamic>;
      final firstOfficeTypeNames = (firstTypes['Office'] as List<dynamic>)
          .whereType<Map>()
          .map((item) => item['en']?.toString() ?? '')
          .toSet();
      expect(firstOfficeTypeNames, contains('M01 W1 Concurrent Type A'));
      expect(firstOfficeTypeNames, isNot(contains('M01 W1 Concurrent Type B')));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')).last);
      await tester.pumpAndSettle();

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingle();
      final decoded =
          jsonDecode(persisted.read<String>('value')) as Map<String, dynamic>;
      final officeTypes = decoded['Office'] as List<dynamic>;
      final names = officeTypes
          .whereType<Map>()
          .map((item) => item['en']?.toString() ?? '')
          .toSet();

      expect(names, contains('M01 W1 Concurrent Type B'));
      expect(names, isNot(contains('M01 W1 Concurrent Type A')));
    },
  );

  testWidgets(
    'EXP-014.concurrency overlapping category renames lose the first stale write',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await tester.pumpWidget(Row(
        children: <Widget>[
          Expanded(child: _expenseApp(store)),
          Expanded(child: _expenseApp(store)),
        ],
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('add_expense')).at(0),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('add_expense')).at(1),
      );
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')).at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')).at(1));
      await tester.pumpAndSettle();

      await _renameCatalogItem(tester, tr, 'Utilities', 'Utilities W1 Rename A');
      await _renameCatalogItem(tester, tr, 'Utilities', 'Utilities W1 Rename B');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')).first);
      await tester.pumpAndSettle();
      final afterFirstRename =
          await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_categories_master_v1'),
        ],
      ).getSingle();
      final firstRenameNames =
          (jsonDecode(afterFirstRename.read<String>('value')) as List)
              .whereType<Map>()
              .map((item) => item['en']?.toString() ?? '')
              .toSet();
      expect(firstRenameNames, contains('Utilities W1 Rename A'));
      expect(firstRenameNames, isNot(contains('Utilities W1 Rename B')));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')).last);
      await tester.pumpAndSettle();

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_categories_master_v1'),
        ],
      ).getSingle();
      final names = (jsonDecode(persisted.read<String>('value')) as List)
          .whereType<Map>()
          .map((item) => item['en']?.toString() ?? '')
          .toSet();
      expect(names, contains('Utilities W1 Rename B'));
      expect(names, isNot(contains('Utilities W1 Rename A')));
    },
  );

  testWidgets(
    'EXP-017.concurrency overlapping type renames lose the first stale write',
    (tester) async {
      tester.view.physicalSize = const Size(1600, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await support.readyPhase5SqliteStore();
      await tester.pumpWidget(Row(
        children: <Widget>[
          Expanded(child: _expenseApp(store)),
          Expanded(child: _expenseApp(store)),
        ],
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('add_expense')).at(0),
      );
      await tester.pumpAndSettle();
      await tester.tap(
        find.widgetWithText(FilledButton, tr.text('add_expense')).at(1),
      );
      await tester.pumpAndSettle();
      final categories = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('expense_category'),
      );
      await tester.tap(categories.at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Office').last);
      await tester.pumpAndSettle();
      await tester.tap(categories.at(1));
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Office').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')).at(0));
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')).at(1));
      await tester.pumpAndSettle();

      await _renameCatalogItem(tester, tr, 'Rent', 'Rent W1 Rename A');
      await _renameCatalogItem(tester, tr, 'Rent', 'Rent W1 Rename B');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')).first);
      await tester.pumpAndSettle();
      final afterFirstRename =
          await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingle();
      final firstTypes = jsonDecode(afterFirstRename.read<String>('value'))
          as Map<String, dynamic>;
      final firstOfficeNames = (firstTypes['Office'] as List)
          .whereType<Map>()
          .map((item) => item['en']?.toString() ?? '')
          .toSet();
      expect(firstOfficeNames, contains('Rent W1 Rename A'));
      expect(firstOfficeNames, isNot(contains('Rent W1 Rename B')));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')).last);
      await tester.pumpAndSettle();

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingle();
      final decoded = jsonDecode(persisted.read<String>('value'))
          as Map<String, dynamic>;
      final office = (decoded['Office'] as List)
          .whereType<Map>()
          .map((item) => item['en']?.toString() ?? '')
          .toSet();
      expect(office, contains('Rent W1 Rename B'));
      expect(office, isNot(contains('Rent W1 Rename A')));
    },
  );
}
