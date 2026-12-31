// T02 targeted integration: 20368a79789fca190de385cd8a531b5f8a2f0c58
// Original witness: test/runtime_audit_t01c_m01_w2_expense_category_owner_path_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-EXP014-XMOD category rename appears in expense entry form after SQLite reopen',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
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

      final addExpense = find.widgetWithText(
        FilledButton,
        tr.text('add_expense'),
      );
      expect(addExpense, findsOneWidget);
      await tester.tap(addExpense);
      await tester.pumpAndSettle();

      final manageCategories = find.byTooltip(
        tr.text('manage_expense_categories'),
      );
      expect(manageCategories, findsOneWidget);
      await tester.tap(manageCategories);
      await tester.pumpAndSettle();

      final utilities = find.widgetWithText(ListTile, 'Utilities');
      expect(utilities, findsOneWidget);
      final edit = find.descendant(
        of: utilities,
        matching: find.byTooltip(tr.text('edit')),
      );
      expect(edit, findsOneWidget);
      await tester.tap(edit);
      await tester.pumpAndSettle();

      final englishName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      expect(englishName, findsOneWidget);
      await tester.enterText(englishName, '   ');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      expect(find.text(tr.text('required')), findsOneWidget);
      expect(find.widgetWithText(AlertDialog, tr.text('edit')), findsOneWidget);

      await tester.enterText(englishName, 'Utilities W2');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      expect(find.text('Utilities W2'), findsOneWidget);

      final renamedCategory = find.widgetWithText(ListTile, 'Utilities W2');
      final renameAgain = find.descendant(
        of: renamedCategory,
        matching: find.byTooltip(tr.text('edit')),
      );
      expect(renameAgain, findsOneWidget);
      await tester.tap(renameAgain);
      await tester.pumpAndSettle();
      await tester.enterText(englishName, 'Utilities W2');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Utilities W2'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle();
      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const [Variable<String>('expense_categories_master_v1')],
      ).getSingle();
      final categories = jsonDecode(persisted.read<String>('value')) as List;
      expect(
        categories.whereType<Map>().map((item) => item['en']),
        contains('Utilities W2'),
      );
      expect(
        categories.whereType<Map>().map((item) => item['en']),
        isNot(contains('Utilities')),
      );

      await tester.pumpWidget(const SizedBox.shrink());
      await support.shutdownPhase5SqliteStoreForTesting();
      final foundation =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(foundation.sqliteFoundationReady, isTrue);
      final reopenedDatabase = SqliteMigrationManager.database!;
      await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
      await LocalDatabaseService.initialize();
      final reopenedStore = AppStore();
      addTearDown(() async {
        await reopenedStore.runtime.prepareForShutdown();
        reopenedStore.dispose();
      });
      await reopenedStore.runtime.initialize();
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: Scaffold(body: ExpensesPage(store: reopenedStore)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedTranslations =
          AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(find.widgetWithText(
        FilledButton,
        reopenedTranslations.text('add_expense'),
      ));
      await tester.pumpAndSettle();
      final categoryDropdown = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText ==
                reopenedTranslations.text('expense_category'),
      );
      expect(categoryDropdown, findsOneWidget);
      final categoryItems = tester
          .widget<DropdownButtonFormField<String>>(categoryDropdown)
          .items;
      expect(categoryItems?.map((item) => item.value), contains('Utilities W2'));

      await tester.tap(categoryDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Utilities W2').last);
      await tester.pumpAndSettle();
      final typeDropdown = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText ==
                reopenedTranslations.text('expense_type'),
      );
      expect(typeDropdown, findsOneWidget);
      await tester.tap(typeDropdown);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Electricity').last);
      await tester.pumpAndSettle();

      final amount = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == reopenedTranslations.text('amount'),
      );
      expect(amount, findsOneWidget);
      await tester.enterText(amount, '37.50');
      await tester.tap(find.widgetWithText(
        FilledButton,
        reopenedTranslations.text('save'),
      ));
      await tester.pumpAndSettle();

      final savedExpense = await SqliteMigrationManager.database!.customSelect(
        'SELECT category, title, amount FROM expenses '
        'WHERE category = ? AND title = ?',
        variables: const [
          Variable<String>('Utilities W2'),
          Variable<String>('Electricity'),
        ],
      ).getSingle();
      expect(savedExpense.read<String>('category'), 'Utilities W2');
      expect(savedExpense.read<String>('title'), 'Electricity');
      expect((savedExpense.read<num>('amount')).toDouble(), 37.5);
    },
  );
}
