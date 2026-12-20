import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/test_business_session_context.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/expense.dart';

Future<VentioDriftDatabase> _openDatabase() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

Future<void> _seedDrawer(VentioDriftDatabase database) async {
  const now = '2026-08-20T00:00:00.000Z';
  await database.customInsert(
    '''
    INSERT INTO cash_locations
      (id, code, name, type, account_id, current_balance, created_at, updated_at,
       store_id, branch_id, device_id)
    VALUES ('drawer-r23', 'DRAW-R23', 'R23 Expense Drawer',
            'cash_drawer', 'acc_cash', 100, ?, ?, 'store-1', 'main', 'dev-1')
    ''',
    variables: const <Variable<Object>>[
      Variable<String>(now),
      Variable<String>(now),
    ],
  );
  await database.customInsert(
    '''
    INSERT INTO cash_drawer_sessions
      (id, drawer_no, cash_location_id, opened_at, status, opening_balance,
       expected_cash, store_id, branch_id)
    VALUES ('shift-r23', 'SHIFT-R23', 'drawer-r23',
            ?, 'open', 100, 100, 'store-1', 'main')
    ''',
    variables: const <Variable<Object>>[Variable<String>(now)],
  );
}

Expense _creditExpense() {
  final at = DateTime.utc(2026, 8, 20, 0, 5);
  return Expense(
    id: 'r23-partially-settled-credit-expense',
    title: 'R23 partially settled credit expense',
    category: 'General',
    amount: 50,
    date: at,
    notes: 'R23 isolated cancellation fixture',
    status: 'Posted',
    createdAt: at,
    updatedAt: at,
    deviceId: 'dev-1',
    syncStatus: 'pending',
    storeId: 'store-1',
    branchId: 'main',
    version: 1,
    lastModifiedByDeviceId: 'dev-1',
  );
}

Future<double> _drawerBalance(VentioDriftDatabase database) async {
  final row = await database.customSelect(
    "SELECT current_balance FROM cash_locations WHERE id = 'drawer-r23'",
  ).getSingle();
  return (row.data['current_balance'] as num).toDouble();
}

Future<Map<String, Object?>> _expenseAndSettlement(
  VentioDriftDatabase database,
) async {
  final row = await database.customSelect(
    '''
    SELECT e.expense_status, co.status AS settlement_status,
           co.journal_entry_id, co.id AS cash_operation_id
    FROM expenses e
    INNER JOIN cash_operations co
      ON co.idempotency_key = 'expense-credit-settlement:'
         || e.id || ':r23-settlement'
    WHERE e.id = ?
    ''',
    variables: const <Variable<Object>>[
      Variable<String>('r23-partially-settled-credit-expense'),
    ],
  ).getSingle();
  return row.data;
}

Future<({double debit, double credit})> _payableTotals(
  VentioDriftDatabase database,
  String payableAccount,
  String cashOperationId,
) async {
  final row = await database.customSelect(
    '''
    SELECT COALESCE(SUM(jl.debit), 0) AS debit,
           COALESCE(SUM(jl.credit), 0) AS credit
    FROM journal_entries je
    INNER JOIN journal_lines jl ON jl.entry_id = je.id
    WHERE je.status IN ('posted', 'reversed') AND je.deleted_at = ''
      AND jl.account_id = ?
      AND (
        (je.reference_type IN ('expense', 'expense_reversal')
         AND je.reference_id = 'r23-partially-settled-credit-expense')
        OR
        (je.reference_type IN
           ('cash_withdrawal', 'cash_withdrawal_reversal')
         AND je.reference_id = ?)
      )
    ''',
    variables: <Variable<Object>>[
      Variable<String>(payableAccount),
      Variable<String>(cashOperationId),
    ],
  ).getSingle();
  return (
    debit: (row.data['debit'] as num).toDouble(),
    credit: (row.data['credit'] as num).toDouble(),
  );
}

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'cancelling a partially settled credit expense rejects or fully unwinds it',
    () async {
      final database = await _openDatabase();
      addTearDown(database.close);
      await _seedDrawer(database);
      const expenseId = 'r23-partially-settled-credit-expense';
      await AccountingService.recordExpenseOnCredit(_creditExpense());
      final payableAccount =
          await AccountingService.resolveCreditExpensePayableAccount(expenseId);
      await CashOperationService(
        database,
        authorization: TestBusinessSessionContext(),
      ).withdrawal(
        cashLocationId: 'drawer-r23',
        cashDrawerSessionId: 'shift-r23',
        counterpartAccountId: payableAccount,
        amount: 20,
        notes: 'Expense credit settlement: $expenseId',
        createdBy: 'r23-audit',
        createdByUserId: 'user-1',
        deviceId: 'dev-1',
        branchId: 'main',
        storeId: 'store-1',
        idempotencyKey: 'expense-credit-settlement:$expenseId:r23-settlement',
        date: DateTime.utc(2026, 8, 20, 12),
      );
      expect(await _drawerBalance(database), 80);
      expect(
        (await AccountingService.readOutstandingCreditExpenseBalances())[
            expenseId],
        30,
      );

      Object? cancellationError;
      try {
        await CashReversalService(database).reverseReference(
          referenceType: 'expense',
          referenceId: expenseId,
          reason: 'R23 settled-expense cancellation probe',
          createdBy: 'r23-audit',
          createdByUserId: 'user-1',
          deviceId: 'dev-1',
          occurredAt: DateTime.utc(2026, 8, 20, 13),
        );
      } catch (error) {
        cancellationError = error;
      }

      final state = await _expenseAndSettlement(database);
      final totals = await _payableTotals(
        database,
        payableAccount,
        state['cash_operation_id'].toString(),
      );
      if (cancellationError != null) {
        expect(cancellationError, isA<StateError>());
        expect(state['expense_status'], 'Posted');
        expect(state['settlement_status'], 'posted');
        expect(await _drawerBalance(database), 80);
        expect(totals.credit - totals.debit, 30);
        expect(
          (await AccountingService.readOutstandingCreditExpenseBalances())[
              expenseId],
          30,
        );
      } else {
        expect(state['expense_status'], 'Cancelled');
        expect(state['settlement_status'], 'reversed');
        expect(await _drawerBalance(database), 100);
        expect(totals.debit, closeTo(totals.credit, 0.000001));
        expect(
          (await AccountingService.readOutstandingCreditExpenseBalances())
              .containsKey(expenseId),
          isFalse,
        );
      }
    },
  );
}
