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
    'EXP-013.failure_atomicity category persistence failure preserves both durable catalogs',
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
      final beforeTypes = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingleOrNull();
      final originalCategories = before?.read<String>('value');
      final originalTypes = beforeTypes?.read<String>('value');
      await db.customStatement('''
        CREATE TRIGGER m01_w1_reject_expense_categories_insert
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_categories_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected expense category setting failure');
        END
        ''');
      await db.customStatement('''
        CREATE TRIGGER m01_w1_reject_expense_categories_update
        BEFORE UPDATE ON settings
        WHEN NEW.key = 'expense_categories_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected expense category setting failure');
        END
        ''');
      addTearDown(() async {
        await db.customStatement(
            'DROP TRIGGER IF EXISTS m01_w1_reject_expense_categories_insert');
        await db.customStatement(
            'DROP TRIGGER IF EXISTS m01_w1_reject_expense_categories_update');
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
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, tr.text('add')));
      await tester.pumpAndSettle();
      final englishName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      await tester.enterText(englishName, 'M01 W1 Atomicity Category');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle();
      final saveError = tester.takeException();
      final after = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_categories_master_v1'),
        ],
      ).getSingleOrNull();
      final afterTypes = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingleOrNull();
      final afterCategories = after?.read<String>('value');
      final afterTypeValue = afterTypes?.read<String>('value');
      final categories = afterCategories == null
          ? const <Object?>[]
          : jsonDecode(afterCategories) as List;

      await tester.tap(find.byType(DropdownButtonFormField<String>).first);
      await tester.pumpAndSettle();

      expect(saveError, isNotNull);
      expect(afterCategories, originalCategories);
      expect(afterTypeValue, originalTypes);
      expect(find.text('M01 W1 Atomicity Category'), findsOneWidget);
      expect(
        categories.whereType<Map>().map((item) => item['en']),
        isNot(contains('M01 W1 Atomicity Category')),
      );
    },
  );

  testWidgets(
    'EXP-016.failure_atomicity type persistence failure keeps the durable type catalog',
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
      final originalTypes = before?.read<String>('value');
      await db.customStatement('''
        CREATE TRIGGER m01_w1_reject_expense_type_insert
        BEFORE INSERT ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected expense type setting failure');
        END
        ''');
      await db.customStatement('''
        CREATE TRIGGER m01_w1_reject_expense_type_update
        BEFORE UPDATE ON settings
        WHEN NEW.key = 'expense_types_master_v1'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected expense type setting failure');
        END
        ''');
      addTearDown(() async {
        await db.customStatement(
            'DROP TRIGGER IF EXISTS m01_w1_reject_expense_type_insert');
        await db.customStatement(
            'DROP TRIGGER IF EXISTS m01_w1_reject_expense_type_update');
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
      final category = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('expense_category'),
      );
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Office').last);
      await tester.pumpAndSettle();
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(TextButton, tr.text('add')));
      await tester.pumpAndSettle();
      final englishName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      await tester.enterText(englishName, 'M01 W1 Atomicity Type');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle();
      final saveError = tester.takeException();
      final after = await db.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('expense_types_master_v1'),
        ],
      ).getSingleOrNull();
      final afterTypes = after?.read<String>('value');
      final decodedTypes = afterTypes == null
          ? const <String, dynamic>{}
          : jsonDecode(afterTypes) as Map<String, dynamic>;
      final officeTypes = decodedTypes['Office'] as List<dynamic>? ?? const [];

      await tester.tap(find.byType(DropdownButtonFormField<String>).last);
      await tester.pumpAndSettle();

      expect(saveError, isNotNull);
      expect(afterTypes, originalTypes);
      expect(find.text('M01 W1 Atomicity Type'), findsOneWidget);
      expect(
        officeTypes.whereType<Map>().map((item) => item['en']),
        isNot(contains('M01 W1 Atomicity Type')),
      );
    },
  );
}
