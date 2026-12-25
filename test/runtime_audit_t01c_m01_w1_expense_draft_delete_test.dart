import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrapExpensesPage(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

Future<void> _setExpenseActor(
  AppStore store,
  String id,
  Set<String> permissions,
) async {
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: id,
      fullName: id,
      username: id,
      roleId: '$id-role',
      passwordHash: '',
      extraPermissions: permissions,
    ),
    currentRole: id,
    permissions: permissions,
    rememberLogin: false,
  );
}

Expense _draftExpense(String id) => Expense(
      id: id,
      title: 'M01 W1 removable draft expense',
      category: 'Office',
      amount: 23.5,
      date: DateTime.utc(2026, 6, 15),
      notes: 'M01 W1 delete witness',
      status: 'Draft',
    );

Future<Map<String, dynamic>> _expenseRow(String id) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT id, expense_status, deleted_at, payload_json '
    'FROM expenses WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(id)],
  ).get();
  if (rows.length != 1) return <String, dynamic>{'count': rows.length};
  return <String, dynamic>{
    'count': rows.length,
    'id': rows.single.read<String>('id'),
    'status': rows.single.read<String>('expense_status'),
    'deleted_at': rows.single.read<String>('deleted_at'),
    'payload': jsonDecode(rows.single.read<String>('payload_json')),
  };
}

Finder _expenseCard(String title) => find.ancestor(
      of: find.text(title),
      matching: find.byType(Card),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'deleting a draft expense soft-deletes and records one sync event',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const expenseId = 'm01-w1-expense-draft-delete';
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(_draftExpense(expenseId));
        return ready;
      }))!;

      await tester.pumpWidget(_wrapExpensesPage(ExpensesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      final card = _expenseCard('M01 W1 removable draft expense');
      expect(card, findsOneWidget);
      final actions = find.descendant(
        of: card,
        matching: find.byType(PopupMenuButton<String>),
      );
      expect(actions, findsOneWidget);
      await tester.tap(actions);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final delete = find.text(tr.text('delete'));
      expect(delete, findsOneWidget);
      await tester.tap(delete);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final confirm = find.widgetWithText(FilledButton, tr.text('delete'));
      expect(confirm, findsOneWidget);
      await tester.tap(confirm);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final persisted = await tester.runAsync(() => _expenseRow(expenseId));
      expect(persisted, isNotNull);
      expect(persisted!['count'], 1);
      expect(persisted['id'], expenseId);
      expect(persisted['status'], 'Draft');
      expect(persisted['deleted_at'], isNotEmpty);
      final payload = persisted['payload'] as Map<String, dynamic>;
      expect(payload['id'], expenseId);
      expect(payload['status'], 'Draft');
      expect(payload['deletedAt'], isNotNull);
      final events = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            "SELECT entity_type, entity_id, operation, payload_json "
            "FROM sync_events WHERE entity_type = 'expense' "
            "AND entity_id = ? AND operation = 'delete'",
            variables: <Variable<Object>>[Variable<String>(expenseId)],
          ).get());
      expect(events, isNotNull);
      expect(events, hasLength(1));
      expect(events!.single.read<String>('entity_type'), 'expense');
      expect(events.single.read<String>('entity_id'), expenseId);
      expect(events.single.read<String>('operation'), 'delete');
      expect(
        jsonDecode(events.single.read<String>('payload_json'))['deletedAt'],
        isNotNull,
      );
      final accounting = await tester.runAsync(() async {
        final db = SqliteMigrationManager.database!;
        final rows = await db.customSelect(
          'SELECT '
          '(SELECT COUNT(*) FROM journal_entries '
          ' WHERE reference_id = ? OR reversed_entry_id IN '
          ' (SELECT id FROM journal_entries WHERE reference_id = ?)) '
          ' AS journal_count, '
          '(SELECT COUNT(*) FROM stock_movements WHERE reference_id = ?) '
          ' AS movement_count, '
          '(SELECT COUNT(*) FROM account_transactions WHERE reference_id = ?) '
          ' AS account_count',
          variables: <Variable<Object>>[
            Variable<String>(expenseId),
            Variable<String>(expenseId),
            Variable<String>(expenseId),
            Variable<String>(expenseId),
          ],
        ).getSingle();
        return rows;
      });
      expect(accounting, isNotNull);
      expect(accounting!.read<int>('journal_count'), 0);
      expect(accounting.read<int>('movement_count'), 0);
      expect(accounting.read<int>('account_count'), 0);
      expect(find.text('M01 W1 removable draft expense'), findsNothing);
      expect(store.commerce.expenses.any((expense) => expense.id == expenseId),
          isFalse);
    },
  );

  testWidgets(
    'expenses viewer cannot access draft deletion action',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const expenseId = 'm01-w1-expense-draft-viewer';
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await ready.commerce.addOrUpdateExpense(_draftExpense(expenseId));
        await _setExpenseActor(
          ready,
          'm01-w1-expense-viewer',
          const <String>{AppPermission.expensesView},
        );
        return ready;
      }))!;

      await tester.pumpWidget(_wrapExpensesPage(ExpensesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      expect(store.security.canViewExpenses, isTrue);
      expect(store.security.canManageExpenses, isFalse);
      final card = _expenseCard('M01 W1 removable draft expense');
      expect(card, findsOneWidget);
      final actions = find.descendant(
        of: card,
        matching: find.byType(PopupMenuButton<String>),
      );
      expect(actions, findsOneWidget);
      await tester.tap(actions);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('delete')), findsNothing);
      final persisted = await tester.runAsync(() => _expenseRow(expenseId));
      expect(persisted, isNotNull);
      expect(persisted!['count'], 1);
      expect(persisted['deleted_at'], isEmpty);
    },
  );

  testWidgets(
    'expense form creates a category and persists the master catalog',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await tester.runAsync(support.readyPhase5SqliteStore);
      await tester.pumpWidget(_wrapExpensesPage(ExpensesPage(store: store!)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('add_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final manageCategories = find.byTooltip(
        tr.text('manage_expense_categories'),
      );
      expect(manageCategories, findsOneWidget);
      await tester.tap(manageCategories);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('add')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final englishName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      expect(englishName, findsOneWidget);
      final catalogBeforeRejectedSave = await tester.runAsync(() =>
          SqliteMigrationManager.database!.customSelect(
            "SELECT value FROM settings "
            "WHERE key = 'expense_categories_master_v1'",
          ).get());
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('required')), findsOneWidget);
      expect(find.text('M01 W1 Audit Category'), findsNothing);
      final catalogAfterRejectedSave = await tester.runAsync(() =>
          SqliteMigrationManager.database!.customSelect(
            "SELECT value FROM settings "
            "WHERE key = 'expense_categories_master_v1'",
          ).get());
      expect(catalogAfterRejectedSave, isNotNull);
      expect(
        catalogAfterRejectedSave!.map((row) => row.data).toList(),
        catalogBeforeRejectedSave!.map((row) => row.data).toList(),
      );
      await tester.enterText(englishName, 'M01 W1 Audit Category');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('M01 W1 Audit Category'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final categoryField = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration?.labelText == tr.text('expense_category'),
      );
      expect(categoryField, findsOneWidget);
      await tester.tap(categoryField);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('M01 W1 Audit Category'), findsOneWidget);
      await tester.tap(find.text('M01 W1 Audit Category').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_categories')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('add')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final duplicateEnglishName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      await tester.enterText(duplicateEnglishName, 'M01 W1 Audit Category');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('M01 W1 Audit Category'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('add')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final typeName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      expect(typeName, findsOneWidget);
      final typesBeforeRejectedSave = await tester.runAsync(() =>
          SqliteMigrationManager.database!.customSelect(
            "SELECT value FROM settings WHERE key = 'expense_types_master_v1'",
          ).get());
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(tr.text('required')), findsOneWidget);
      final typesAfterRejectedSave = await tester.runAsync(() =>
          SqliteMigrationManager.database!.customSelect(
            "SELECT value FROM settings WHERE key = 'expense_types_master_v1'",
          ).get());
      expect(typesAfterRejectedSave, isNotNull);
      expect(
        typesAfterRejectedSave!.map((row) => row.data).toList(),
        typesBeforeRejectedSave!.map((row) => row.data).toList(),
      );
      await tester.enterText(typeName, 'M01 W1 Audit Type');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('M01 W1 Audit Type'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final typeField = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration?.labelText == tr.text('expense_type'),
      );
      expect(typeField, findsOneWidget);
      await tester.tap(typeField);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('M01 W1 Audit Type'), findsOneWidget);
      await tester.tap(find.text('M01 W1 Audit Type').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.byTooltip(tr.text('manage_expense_types')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('add')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final duplicateTypeName = find.byWidgetPredicate(
        (widget) =>
            widget is TextFormField &&
            widget.decoration?.labelText == tr.text('english_name'),
      );
      await tester.enterText(duplicateTypeName, 'M01 W1 Audit Type');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.descendant(
          of: find.byType(AlertDialog),
          matching: find.text('M01 W1 Audit Type'),
        ),
        findsOneWidget,
      );
      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final persistedCatalog = await tester.runAsync(() async {
        final row = await SqliteMigrationManager.database!.customSelect(
          "SELECT value FROM settings "
          "WHERE key = 'expense_categories_master_v1'",
        ).getSingle();
        return jsonDecode(row.read<String>('value')) as List<dynamic>;
      });
      expect(persistedCatalog, isNotNull);
      final matchingCatalogItems =
          (persistedCatalog! as List<dynamic>)
              .whereType<Map<String, dynamic>>()
              .where((item) => item['en'] == 'M01 W1 Audit Category')
              .toList();
      expect(matchingCatalogItems, hasLength(1));
      final persistedTypes = await tester.runAsync(() async {
        final row = await SqliteMigrationManager.database!.customSelect(
          "SELECT value FROM settings "
          "WHERE key = 'expense_types_master_v1'",
        ).getSingle();
        return jsonDecode(row.read<String>('value')) as Map<String, dynamic>;
      });
      expect(persistedTypes, isNotNull);
      final categoryTypes = (persistedTypes!['M01 W1 Audit Category'] as List<dynamic>)
          .whereType<Map<String, dynamic>>()
          .where((item) => item['en'] == 'M01 W1 Audit Type')
          .toList();
      expect(categoryTypes, hasLength(1));

      final originalDatabase = SqliteMigrationManager.database!;
      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedStore = await tester.runAsync(() async {
        await support.shutdownPhase5SqliteStoreForTesting();
        final foundation =
            await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
        expect(foundation.sqliteFoundationReady, isTrue);
        final reopenedDatabase = SqliteMigrationManager.database!;
        expect(identical(reopenedDatabase, originalDatabase), isFalse);
        await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
        await LocalDatabaseService.initialize();
        final reopened = AppStore();
        addTearDown(() async {
          await reopened.runtime.prepareForShutdown();
          reopened.dispose();
        });
        await reopened.runtime.initialize();
        await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);
        return reopened;
      });
      await tester.pumpWidget(
        _wrapExpensesPage(ExpensesPage(store: reopenedStore!)),
      );
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('add_expense')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedCategoryField = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration?.labelText == tr.text('expense_category'),
      );
      expect(reopenedCategoryField, findsOneWidget);
      await tester.tap(reopenedCategoryField);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('M01 W1 Audit Category'), findsOneWidget);
      await tester.tap(find.text('M01 W1 Audit Category').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedTypeField = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration?.labelText == tr.text('expense_type'),
      );
      expect(reopenedTypeField, findsOneWidget);
      await tester.tap(reopenedTypeField);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('M01 W1 Audit Type'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets(
    'expenses viewer cannot open category creation controls',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await tester.runAsync(support.readyPhase5SqliteStore);
      await _setExpenseActor(
        store!,
        'm01-w1-expense-category-viewer',
        const <String>{AppPermission.expensesView},
      );
      await tester.pumpWidget(_wrapExpensesPage(ExpensesPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(ExpensesPage)));
      expect(store.security.canViewExpenses, isTrue);
      expect(store.security.canManageExpenses, isFalse);
      final addExpense = find.widgetWithText(
        FilledButton,
        tr.text('add_expense'),
      );
      expect(addExpense, findsOneWidget);
      expect(tester.widget<FilledButton>(addExpense).onPressed, isNull);
      expect(
        find.byTooltip(tr.text('manage_expense_categories')),
        findsNothing,
      );
      final catalogRows = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect(
            "SELECT value FROM settings "
            "WHERE key = 'expense_categories_master_v1'",
          ).get());
      expect(catalogRows, isNotNull);
      expect(catalogRows, isEmpty);
    },
  );
}
