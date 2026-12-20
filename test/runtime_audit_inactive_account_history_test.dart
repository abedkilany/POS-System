import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<int> _countRows(
  VentioDriftDatabase database,
  String sql,
  String referenceId,
) async {
  final row = await database.customSelect(
    sql,
    variables: <Variable<Object>>[Variable<String>(referenceId)],
  ).getSingle();
  return (row.data['c'] as num?)?.toInt() ?? 0;
}

void main() {
  group('R17 inactive-account history reporting', () {
    tearDown(support.shutdownPhase5SqliteStoreForTesting);

    test(
      'deactivating a custom expense account keeps its posted history visible in reports',
      () async {
        await support.readyPhase5SqliteStore();
        final database = SqliteMigrationManager.database!;
        final expense = await AccountingService.createAccount(
          code: '9976',
          name: 'R17 historical expense fixture',
          type: 'expense',
          normalBalance: 'debit',
          subtype: 'operating_expense',
        );
        final cash = await AccountingService.resolveAccountRole('cash');
        final entryDate = DateTime.utc(2037, 4, 12, 10);
        const referenceId = 'r17-inactive-expense-history';
        await AccountingService.createPostedEntry(
          JournalEntryDraft(
            entryDate: entryDate,
            referenceType: 'audit_r17',
            referenceId: referenceId,
            referenceNo: referenceId,
            description: 'R17 custom account history fixture',
            lines: <JournalLineDraft>[
              JournalLineDraft(
                accountId: expense.id,
                debit: 25,
                credit: 0,
                memo: 'Historical operating expense',
              ),
              JournalLineDraft(
                accountId: cash,
                debit: 0,
                credit: 25,
                memo: 'Cash counterpart',
              ),
            ],
          ),
        );

        final beforeLedger = await AccountingService.generalLedgerReport(
          accountId: expense.id,
          from: entryDate.subtract(const Duration(days: 1)),
          to: entryDate.add(const Duration(days: 1)),
        );
        expect(beforeLedger, hasLength(1));
        expect(beforeLedger.single.totalDebit, 25);
        expect(beforeLedger.single.lines, hasLength(1));
        final beforeTrialBalance = await AccountingService.trialBalanceReport(
          from: entryDate.subtract(const Duration(days: 1)),
          to: entryDate.add(const Duration(days: 1)),
        );
        final beforeRow = beforeTrialBalance.singleWhere(
          (row) => row.accountId == expense.id,
        );
        expect(beforeRow.debit, 25);
        final beforeIncomeStatement =
            await AccountingService.incomeStatementReport(
          from: entryDate.subtract(const Duration(days: 1)),
          to: entryDate.add(const Duration(days: 1)),
        );
        expect(
          beforeIncomeStatement.expenseLines
              .singleWhere((line) => line.accountId == expense.id)
              .amount,
          25,
        );

        await AccountingService.setAccountActive(
          accountId: expense.id,
          active: false,
        );

        final allAccounts = await AccountingService.listAccounts(
          activeOnly: false,
        );
        expect(
          allAccounts.singleWhere((account) => account.id == expense.id).isActive,
          isFalse,
        );
        expect(
          await _countRows(
            database,
            '''
            SELECT COUNT(*) AS c
            FROM journal_entries
            WHERE reference_type = 'audit_r17' AND reference_id = ?
              AND status = 'posted' AND deleted_at = ''
            ''',
            referenceId,
          ),
          1,
        );
        expect(
          await _countRows(
            database,
            '''
            SELECT COUNT(*) AS c
            FROM journal_lines
            WHERE account_id = ?
            ''',
            expense.id,
          ),
          1,
        );

        final afterLedger = await AccountingService.generalLedgerReport(
          accountId: expense.id,
          from: entryDate.subtract(const Duration(days: 1)),
          to: entryDate.add(const Duration(days: 1)),
        );
        expect(afterLedger, hasLength(1));
        expect(afterLedger.single.totalDebit, 25);
        expect(afterLedger.single.lines, hasLength(1));
        final afterTrialBalance = await AccountingService.trialBalanceReport(
          from: entryDate.subtract(const Duration(days: 1)),
          to: entryDate.add(const Duration(days: 1)),
        );
        final afterRow = afterTrialBalance.singleWhere(
          (row) => row.accountId == expense.id,
        );
        expect(afterRow.debit, 25);
        final afterIncomeStatement =
            await AccountingService.incomeStatementReport(
          from: entryDate.subtract(const Duration(days: 1)),
          to: entryDate.add(const Duration(days: 1)),
        );
        expect(
          afterIncomeStatement.expenseLines
              .singleWhere((line) => line.accountId == expense.id)
              .amount,
          25,
        );
      },
    );
  });
}
