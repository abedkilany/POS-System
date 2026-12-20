import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
  });

  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'editing a posted expense account cannot reclassify its historical statements',
    () async {
      addTearDown(database.close);
      final expense = await AccountingService.createAccount(
        code: '9973',
        name: 'R27 historical expense account',
        type: 'expense',
        normalBalance: 'debit',
        subtype: 'operating_expense',
      );
      final entryDate = DateTime.utc(2038, 6, 12, 9);
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: entryDate,
          referenceType: 'audit_r27_account_type',
          referenceId: 'r27-expense-type-history',
          description: 'R27 account classification fixture',
          lines: <JournalLineDraft>[
            JournalLineDraft(
              accountId: expense.id,
              debit: 25,
              credit: 0,
            ),
            const JournalLineDraft(
              accountId: 'acc_cash',
              debit: 0,
              credit: 25,
            ),
          ],
        ),
      );

      Object? editError;
      try {
        await AccountingService.updateAccount(
          accountId: expense.id,
          code: expense.code,
          name: expense.name,
          type: 'asset',
          normalBalance: 'credit',
          subtype: 'current_asset',
          parentId: expense.parentId,
          currency: expense.currency,
          description: expense.description,
          isPostable: expense.isPostable,
        );
      } catch (error) {
        editError = error;
      }

      if (editError != null) {
        expect(
          editError,
          anyOf(isA<StateError>(), isA<ArgumentError>()),
        );
      }
      final trialBalance = await AccountingService.trialBalanceReport(
        from: entryDate.subtract(const Duration(days: 1)),
        to: entryDate.add(const Duration(days: 1)),
      );
      final historicalAccount = trialBalance.singleWhere(
        (row) => row.accountId == expense.id,
      );
      final incomeStatement = await AccountingService.incomeStatementReport(
        from: entryDate.subtract(const Duration(days: 1)),
        to: entryDate.add(const Duration(days: 1)),
      );
      final historicalExpense = incomeStatement.expenseLines.where(
        (line) => line.accountId == expense.id,
      );

      expect(
        historicalAccount.accountType,
        'expense',
        reason: 'Current account edits must not reclassify earlier postings.',
      );
      expect(historicalAccount.debit, 25);
      expect(historicalExpense, hasLength(1));
      expect(historicalExpense.single.amount, 25);

      final savedAccount = (await AccountingService.listAccounts(
        activeOnly: false,
      ))
          .singleWhere((account) => account.id == expense.id);
      if (editError != null) {
        expect(savedAccount.type, 'expense');
        expect(savedAccount.normalBalance, 'debit');
      } else {
        expect(savedAccount.type, 'asset');
        expect(savedAccount.normalBalance, 'credit');
      }
    },
  );
}
