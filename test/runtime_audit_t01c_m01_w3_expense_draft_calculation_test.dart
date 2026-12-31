import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/expenses/expenses_page.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-EXP002-CALCULATION
  testWidgets('editing an LBP draft persists its converted USD amount',
      (tester) async {
    tester.view.physicalSize = const Size(1440, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    await store.security.applySessionUser(
      activeUser: store.security.activeUser!,
      currentRole: 'M01 W3 expense editor',
      permissions: <String>{
        AppPermission.expensesView,
        AppPermission.expensesManage,
      },
      rememberLogin: false,
    );
    const expenseId = 'm01-w3-exp002-calculation';
    final exchangeRate = store.runtime.profile.usdToLbpRate;
    await store.commerce.addOrUpdateExpense(
      Expense(
        id: expenseId,
        title: 'Electricity',
        category: 'Utilities',
        amount: 10,
        originalAmount: 11000,
        originalCurrency: 'LBP',
        exchangeRateAtEntry: exchangeRate,
        date: DateTime(2026, 2, 15),
        notes: 'Calculation edit fixture',
        status: 'Draft',
      ),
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
    await tester.tap(find.byType(PopupMenuButton<String>).first);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.tap(find.text(tr.text('edit_expense')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    await tester.enterText(find.byType(TextFormField).first, '22000');
    await tester.tap(find.text(tr.text('save')).last);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final persisted = await SqliteMigrationManager.database!.customSelect(
      'SELECT amount, original_amount, original_currency, '
      'exchange_rate_at_entry, expense_status FROM expenses WHERE id = ?',
      variables: const <Variable<Object>>[Variable<String>(expenseId)],
    ).getSingle();
    final persistedRate =
        persisted.read<double>('exchange_rate_at_entry');
    final expectedUsdAmount = 22000 / persistedRate;
    expect(persistedRate, exchangeRate);
    expect(persisted.read<double>('amount'), closeTo(expectedUsdAmount, 1e-8));
    expect(persisted.read<double>('original_amount'), 22000);
    expect(persisted.read<String>('original_currency'), 'LBP');
    expect(expectedUsdAmount * persistedRate, closeTo(22000, 1e-6));
    expect(persisted.read<String>('expense_status'), 'Draft');
    expect(tester.takeException(), isNull);
  });
}
