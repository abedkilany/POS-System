import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_ledger_service.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/cash_ledger_transaction.dart';
import 'package:ventio/models/expense.dart';

import 'support/test_business_session_context.dart';

const _createdAt = '2026-09-07T12:00:00.000Z';
const _expenseId = 'r12-a1-w2-exp009';
const _refundReference = 'r12-a1-w2-exp009:reversal';

Future<VentioDriftDatabase> _openDatabase() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  await AccountingService.updateDefaultVatRatePercent(
    0,
    authorization: TestBusinessSessionContext(),
  );
  await database.customInsert(
    '''INSERT INTO cash_locations
      (id, code, name, type, account_id, current_balance, created_at, updated_at,
       store_id, branch_id, device_id)
      VALUES ('r12-exp009-drawer', 'R12-EXP009', 'R12 expense refund drawer',
              'cash_drawer', 'acc_cash', 100, ?, ?, 'r12-store', 'main', 'r12-device')''',
    variables: const <Variable<Object>>[
      Variable<String>(_createdAt),
      Variable<String>(_createdAt),
    ],
  );
  await database.customInsert(
    '''INSERT INTO cash_drawer_sessions
      (id, drawer_no, cash_location_id, opened_at, status, opening_balance,
       expected_cash, store_id, branch_id)
      VALUES ('r12-exp009-session', 'R12-EXP009', 'r12-exp009-drawer', ?,
              'open', 100, 100, 'r12-store', 'main')''',
    variables: const <Variable<Object>>[Variable<String>(_createdAt)],
  );
  return database;
}

Future<void> _seedExpenseAndOverpayment(VentioDriftDatabase database) async {
  final date = DateTime.utc(2026, 9, 7, 12);
  await AccountingService.recordExpense(
    Expense(
      id: _expenseId,
      title: 'R12 refundable expense',
      category: 'Office',
      amount: 80,
      date: date,
      notes: 'R12 refund reversal fixture',
      status: 'Posted',
      createdAt: date,
      updatedAt: date,
      deviceId: 'r12-device',
      storeId: 'r12-store',
      branchId: 'main',
      lastModifiedByDeviceId: 'r12-device',
    ),
  );
  await CashLedgerService(database).append(
    CashLedgerTransaction(
      id: 'r12-exp009-extra-paid',
      type: 'expense',
      direction: 'out',
      amount: 20,
      cashLocationId: 'r12-exp009-drawer',
      cashDrawerSessionId: 'r12-exp009-session',
      referenceType: 'expense',
      referenceId: _expenseId,
      referenceNumber: 'R12 additional expense payment',
      createdBy: 'R12 W2',
      createdByUserId: 'r12-user',
      deviceId: 'r12-device',
      branchId: 'main',
      storeId: 'r12-store',
      idempotencyKey: 'expense:$_expenseId:extra-paid',
      occurredAt: DateTime.utc(2026, 9, 7, 12, 1),
    ),
  );
  await database.customStatement(
    "UPDATE cash_locations SET current_balance = 0 WHERE id = 'r12-exp009-drawer'",
  );
  await database.customStatement(
    "UPDATE cash_drawer_sessions SET expected_cash = 0 WHERE id = 'r12-exp009-session'",
  );
}

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'AUD-T01C-R12-A1-W2-EXP009-ROUTE cash refund UI delegates through AppStore to voucher service',
    () {
      final cashPage = File('lib/features/cash/cash_page_methods_02.dart')
          .readAsStringSync();
      final appStore = File('lib/data/app_store_warehouse_cash_settlement.dart')
          .readAsStringSync();

      expect(cashPage, contains('widget.store.commerce.refundExpenseCash('));
      expect(appStore, contains('PaymentVoucherService(sqliteDb).refundExpenseCash('));
    },
  );

  test(
    'AUD-T01C-R12-A1-W2-EXP009-REVERSAL refund reversal restores cash and links equal opposite history',
    () async {
      final database = await _openDatabase();
      addTearDown(database.close);
      await _seedExpenseAndOverpayment(database);

      await PaymentVoucherService(database).refundExpenseCash(
        expenseId: _expenseId,
        expenseTitle: 'R12 refundable expense',
        requestedAmount: 20,
        maxRefundAmount: 20,
        cashLocationId: 'r12-exp009-drawer',
        cashDrawerSessionId: 'r12-exp009-session',
        refundKey: 'reversal',
      );
      await CashReversalService(database).reverseReference(
        referenceType: 'expense_refund',
        referenceId: _refundReference,
        reason: 'Undo the expense refund',
        createdBy: 'R12 W2',
        createdByUserId: 'r12-user',
        deviceId: 'r12-device',
        occurredAt: DateTime.utc(2026, 9, 7, 12, 2),
      );

      final cash = await database.customSelect(
        '''SELECT id, direction, amount, reversal_of_id, reference_type, reference_id
           FROM cash_ledger_transactions
           WHERE reference_type IN ('expense_refund', 'expense_refund_reversal')
             AND reference_id = ? AND deleted_at = ''
           ORDER BY reversal_of_id''',
        variables: const <Variable<Object>>[
          Variable<String>(_refundReference),
        ],
      ).get();
      expect(cash, hasLength(2));
      final originalCash = cash.singleWhere(
        (row) => row.data['reference_type'] == 'expense_refund',
      );
      final reversedCash = cash.singleWhere(
        (row) => row.data['reference_type'] == 'expense_refund_reversal',
      );
      expect(originalCash.data['direction'], 'in');
      expect(originalCash.data['amount'], 20);
      expect(reversedCash.data['direction'], 'out');
      expect(reversedCash.data['amount'], originalCash.data['amount']);
      expect(reversedCash.data['reversal_of_id'], originalCash.data['id']);

      final journals = await database.customSelect(
        '''SELECT id, status, reference_type, reversed_entry_id
           FROM journal_entries
           WHERE reference_id = ? AND reference_type IN
             ('expense_refund', 'expense_refund_reversal') AND deleted_at = ''
           ORDER BY reference_type''',
        variables: const <Variable<Object>>[
          Variable<String>(_refundReference),
        ],
      ).get();
      expect(journals, hasLength(2));
      final originalJournal = journals.singleWhere(
        (row) => row.data['reference_type'] == 'expense_refund',
      );
      final reversedJournal = journals.singleWhere(
        (row) => row.data['reference_type'] == 'expense_refund_reversal',
      );
      expect(originalJournal.data['status'], 'reversed');
      expect(reversedJournal.data['status'], 'posted');
      expect(
        reversedJournal.data['reversed_entry_id'],
        originalJournal.data['id'],
      );

      final lineComparison = await database.customSelect(
        '''SELECT original.account_id, original.debit, original.credit,
                  reversal.debit AS reversal_debit,
                  reversal.credit AS reversal_credit
           FROM journal_lines original
           JOIN journal_lines reversal ON reversal.account_id = original.account_id
           WHERE original.entry_id = ? AND reversal.entry_id = ?''',
        variables: <Variable<Object>>[
          Variable<String>(originalJournal.data['id'].toString()),
          Variable<String>(reversedJournal.data['id'].toString()),
        ],
      ).get();
      expect(lineComparison, hasLength(2));
      for (final line in lineComparison) {
        expect(line.data['reversal_debit'], line.data['credit']);
        expect(line.data['reversal_credit'], line.data['debit']);
      }

      final cashBalance = await database.customSelect(
        "SELECT current_balance FROM cash_locations WHERE id = 'r12-exp009-drawer'",
      ).getSingle();
      expect(cashBalance.data['current_balance'], 0);
      final audit = await database.customSelect(
        '''SELECT action, entity_id FROM accounting_audit_log
           WHERE action = 'reverse_entry' AND entity_id = ?''',
        variables: <Variable<Object>>[
          Variable<String>(originalJournal.data['id'].toString()),
        ],
      ).getSingle();
      expect(audit.data['entity_id'], originalJournal.data['id']);
    },
  );
}
