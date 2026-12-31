// T02 targeted integration: 9746a8269680fe8873265698c82b506e66e1112b
// Original witness: test/runtime_audit_t01c_m01_w2_expense_type_owner_path_test.dart
// Only the ledger-routed test registrations are retained; runtime NOT_RUN.
import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-EXP017-RETRY-RESTART type edit persists once across replay and SQLite reopen',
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

      await tester.tap(find.widgetWithText(
        FilledButton,
        tr.text('add_expense'),
      ));
      await tester.pumpAndSettle();

      final category = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText == tr.text('expense_category'),
      );
      expect(category, findsOneWidget);
      await tester.tap(category);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Office').last);
      await tester.pumpAndSettle();

      final manageTypes = find.byTooltip(tr.text('manage_expense_types'));
      expect(manageTypes, findsOneWidget);
      await tester.tap(manageTypes);
      await tester.pumpAndSettle();

      final rent = find.widgetWithText(ListTile, 'Rent');
      expect(rent, findsOneWidget);
      final edit = find.descendant(
        of: rent,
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
      await tester.enterText(englishName, '  ');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      expect(find.text(tr.text('required')), findsOneWidget);
      expect(find.widgetWithText(AlertDialog, tr.text('edit')), findsOneWidget);

      await tester.enterText(englishName, 'Rent W2');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      expect(find.text('Rent W2'), findsOneWidget);

      final renamedType = find.widgetWithText(ListTile, 'Rent W2');
      final renameAgain = find.descendant(
        of: renamedType,
        matching: find.byTooltip(tr.text('edit')),
      );
      expect(renameAgain, findsOneWidget);
      await tester.tap(renameAgain);
      await tester.pumpAndSettle();
      await tester.enterText(englishName, 'Rent W2');
      await tester.tap(find.widgetWithText(FilledButton, tr.text('save')).last);
      await tester.pumpAndSettle();
      expect(find.widgetWithText(ListTile, 'Rent W2'), findsOneWidget);

      await tester.tap(find.widgetWithText(FilledButton, tr.text('done')));
      await tester.pumpAndSettle();
      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const [Variable<String>('expense_types_master_v1')],
      ).getSingle();
      final types =
          jsonDecode(persisted.read<String>('value')) as Map<String, dynamic>;
      final officeTypes = types['Office'] as List<dynamic>;
      expect(
        officeTypes
            .whereType<Map>()
            .map((item) => item['en']),
        contains('Rent W2'),
      );
      expect(
        officeTypes
            .whereType<Map>()
            .map((item) => item['en']),
        isNot(contains('Rent')),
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
      final reopenedCategory = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText ==
                reopenedTranslations.text('expense_category'),
      );
      await tester.tap(reopenedCategory);
      await tester.pumpAndSettle();
      await tester.tap(find.textContaining('Office').last);
      await tester.pumpAndSettle();
      final reopenedType = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField<String> &&
            widget.decoration.labelText ==
                reopenedTranslations.text('expense_type'),
      );
      final reopenedTypeItems =
          tester.widget<DropdownButtonFormField<String>>(reopenedType).items;
      expect(reopenedTypeItems?.map((item) => item.value), contains('Rent W2'));
    },
  );

  testWidgets(
    'AUD-T01C-M01-W2-EXP014-PERM category manager is unreachable without expense management permission',
    (tester) async {
      final store = await support.readyPhase5SqliteStore();
      const id = 'm01-w2-expense-viewer';
      final grants = <AppPermission>{AppPermission.expensesView};
      await store.security.applySessionUser(
        activeUser: AppUser(
          id: id,
          fullName: 'M01 W2 expense viewer',
          username: id,
          roleId: 'm01-w2-expense-viewer-role',
          passwordHash: '',
          extraPermissions: grants,
        ),
        currentRole: 'M01 W2 expense viewer',
        permissions: grants,
        rememberLogin: false,
      );
      expect(store.security.canViewExpenses, isTrue);
      expect(store.security.canManageExpenses, isFalse);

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
      expect(tester.widget<FilledButton>(addExpense).onPressed, isNull);
      expect(find.byTooltip(tr.text('manage_expense_types')), findsNothing);
      expect(find.byTooltip(tr.text('manage_expense_categories')), findsNothing);
    },
  );
}
