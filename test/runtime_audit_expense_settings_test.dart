import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

String _source(String path) =>
    File(path).readAsStringSync().replaceAll('\r\n', '\n');

void main() {
  group('Expense draft behavior', () {
    late AppStore store;

    setUp(() async {
      store = await support.readyPhase5SqliteStore();
    });

    tearDown(() async {
      await support.shutdownPhase5SqliteStoreForTesting();
    });

    test(
      'expense draft edits update fields while invalid values are rejected',
      () async {
        final date = DateTime.utc(2026, 12, 10);
        await store.commerce.addOrUpdateExpense(
          Expense(
            id: 'audit-expense-draft',
            title: '  Store rent  ',
            category: '  Rent ',
            amount: 100,
            date: date,
            notes: 'Initial note',
            status: 'Draft',
            createdAt: date,
            updatedAt: date,
          ),
        );
        var expense = store.commerce.expenses
            .singleWhere((item) => item.id == 'audit-expense-draft');
        expect(expense.status, 'Draft');
        expect(expense.title, '  Store rent  ');
        expect(expense.category, '  Rent ');

        await store.commerce.addOrUpdateExpense(
          expense.copyWith(
            title: 'Monthly store rent',
            category: 'Occupancy',
            amount: 125,
            notes: 'Updated draft',
          ),
        );
        expense = store.commerce.expenses
            .singleWhere((item) => item.id == 'audit-expense-draft');
        expect(expense.title, 'Monthly store rent');
        expect(expense.category, 'Occupancy');
        expect(expense.amount, 125);
        expect(expense.notes, 'Updated draft');
        expect(expense.status, 'Draft');

        await expectLater(
          store.commerce.addOrUpdateExpense(
            expense.copyWith(title: ' ', amount: 125),
          ),
          throwsArgumentError,
        );
        await expectLater(
          store.commerce.addOrUpdateExpense(
            expense.copyWith(title: 'Invalid amount', amount: 0),
          ),
          throwsArgumentError,
        );
        expect(
          store.commerce.expenses
              .singleWhere((item) => item.id == 'audit-expense-draft')
              .amount,
          125,
        );
      },
    );
  });

  group('Expense refund and print source contracts', () {
    test(
      'expense cash refund is limited to an available posted-expense overpayment',
      () {
        final cashPage = _source('lib/features/cash/cash_page_methods_02.dart');
        final settlement =
            _source('lib/data/app_store_warehouse_cash_settlement.dart');

        expect(cashPage, contains('widget.store.security.canManageExpenses'));
        expect(cashPage, contains('refundableExpenseCashAmount(expense.id)'));
        expect(cashPage, contains("kind == 'expense'"));
        expect(cashPage, contains('widget.store.commerce.refundExpenseCash('));
        expect(settlement, contains('if (expense == null || expense.isDeleted || !expense.isPosted)'));
        expect(settlement, contains('final overpayment = max(0.0, paid - expense.amount)'));
        expect(settlement, contains('final requested = amount ?? available'));
        expect(settlement, contains('requestedAmount: min(requested, available)'));
        expect(settlement, contains("refundKey: 'manual:"));
      },
    );

    test(
      'expense statement print maps the selected account and date range to the report service',
      () {
        final page = _source('lib/features/expenses/expenses_page_split_01.dart');
        final actions = _source('lib/features/accounts/account_statement_actions.dart');

        expect(page, contains('printExpenseStatementForPeriod('));
        expect(actions, contains('Future<void> printExpenseStatementForPeriod('));
        expect(actions, contains('AccountingService.listAccounts(activeOnly: true)'));
        expect(actions, contains('_resolveExpenseAccountIds(store.commerce.expenses)'));
        expect(actions, contains('AccountStatementPdfService.printExpenseStatement('));
        expect(actions, contains('from: _startOfDay(range.start)'));
        expect(actions, contains('to: _endOfDay(range.end)'));
        expect(actions, contains('expenseAccountRoleKeyForReport'));
      },
    );

    test(
      'individual expense print passes the selected expense and store profile to PDF output',
      () {
        final page = _source('lib/features/expenses/expenses_page_split_01.dart');

        expect(page, contains('onPrint: () => _printExpense(context, expense)'));
        expect(page, contains('Future<void> _printExpense(BuildContext context, Expense expense) async'));
        expect(page, contains('ExpensePdfService.printExpense('));
        expect(page, contains('expense: expense,'));
        expect(page, contains('profile: widget.store.runtime.profile'));
        expect(page, contains("tr.text('pdf_action_failed')"));
      },
    );
  });

  group('Expense category and type source contracts', () {
    test(
      'category catalog supports creation, rename propagation, duplicate checks, and used-item archiving',
      () {
        final source = _source('lib/features/expenses/expenses_page_split_03.dart');

        expect(source, contains('Future<void> _openCategoryManager(BuildContext context) async'));
        expect(source, contains('items: _categories'));
        expect(source, contains('expense.category.trim().toLowerCase() == name.toLowerCase()'));
        expect(source, contains('_typesByCategory.remove(oldName)'));
        expect(source, contains('_typesByCategory[newName] = existingTypes'));
        expect(source, contains('if (_nameExists(items, edited.en, except: item.en)) return;'));
        expect(source, contains('if (_nameExists(items, added.en)) return;'));
        expect(source, contains('if (isUsed(item.en))'));
        expect(source, contains('item.copyWith(archived: true)'));
        expect(source, contains('items.removeAt(position)'));
        expect(source, contains('items.add(added)'));
        expect(source, contains('await _saveCatalog();'));
        expect(source, contains('LocalDatabaseService.setString(_categoriesKey'));
      },
    );

    test(
      'type catalog is scoped to the selected category and tracks edits and archive/delete rules',
      () {
        final source = _source('lib/features/expenses/expenses_page_split_03.dart');

        expect(source, contains('Future<void> _openTypeManager(BuildContext context) async'));
        expect(source, contains('final category = selectedCategory'));
        expect(source, contains('_typesByCategory.putIfAbsent(category'));
        expect(source, contains('expense.category.trim().toLowerCase() == category.toLowerCase()'));
        expect(source, contains('expense.title.trim().toLowerCase() == name.toLowerCase()'));
        expect(source, contains('if (selectedExpenseType == oldName) selectedExpenseType = newName;'));
        expect(source, contains('items[position] = edited'));
        expect(source, contains('item.copyWith(archived: true)'));
        expect(source, contains('items.removeAt(position)'));
        expect(source, contains('LocalDatabaseService.setString('));
        expect(source, contains('jsonEncode(_typesByCategory.map((key, value)'));
      },
    );
  });
}
