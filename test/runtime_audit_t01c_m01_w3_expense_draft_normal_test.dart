import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-EXP001-NORMAL
  testWidgets('expense form creates and persists an unposted draft',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    await store.security.applySessionUser(
      activeUser: store.security.activeUser!,
      currentRole: 'M01 W3 expense manager',
      permissions: <String>{
        AppPermission.expensesView,
        AppPermission.expensesManage,
      },
      rememberLogin: false,
    );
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
    await tester.tap(find.text(tr.text('add_expense')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final category = find.byType(DropdownButtonFormField<String>).first;
    await tester.tap(category);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Utilities').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    final expenseType = find.byType(DropdownButtonFormField<String>).at(1);
    await tester.tap(expenseType);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text('Electricity').last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextFormField).first, '42.50');
    await tester.tap(find.text(tr.text('save')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final expense = store.commerce.expenses.singleWhere(
      (item) => item.title == 'Electricity' && item.category == 'Utilities',
    );
    final persisted = await SqliteMigrationManager.database!.customSelect(
      'SELECT title, category, amount, expense_status FROM expenses WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(expense.id)],
    ).getSingle();
    expect(persisted.read<String>('title'), 'Electricity');
    expect(persisted.read<String>('category'), 'Utilities');
    expect(persisted.read<double>('amount'), 42.5);
    expect(persisted.read<String>('expense_status'), 'Draft');
    expect(find.text(tr.text('expense_saved_as_draft')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
