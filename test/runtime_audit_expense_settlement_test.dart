import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/test_business_session_context.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/expense.dart';

Future<VentioDriftDatabase> _openDb() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

Future<void> _seedDrawer(VentioDriftDatabase db) async {
  const now = '2026-08-20T00:00:00.000Z';
  await db.customInsert(
    '''
    INSERT INTO cash_locations
      (id, code, name, type, account_id, current_balance, created_at, updated_at,
       store_id, branch_id, device_id)
    VALUES ('drawer-exp-settle', 'DRAW-EXP-SETTLE', 'Expense Drawer',
            'cash_drawer', 'acc_cash', 100, ?, ?, 'store-1', 'main', 'dev-1')
    ''',
    variables: const <Variable<Object>>[
      Variable<String>(now),
      Variable<String>(now),
    ],
  );
  await db.customInsert(
    '''
    INSERT INTO cash_drawer_sessions
      (id, drawer_no, cash_location_id, opened_at, status, opening_balance,
       expected_cash, store_id, branch_id)
    VALUES ('shift-exp-settle', 'SHIFT-EXP-SETTLE', 'drawer-exp-settle',
            ?, 'open', 100, 100, 'store-1', 'main')
    ''',
    variables: const <Variable<Object>>[Variable<String>(now)],
  );
}

Expense _creditExpense() {
  final at = DateTime.utc(2026, 8, 20, 0, 5);
  return Expense(
    id: 'expense-credit-settlement',
    title: 'Approved credit expense',
    category: 'General',
    amount: 50,
    date: at,
    notes: 'credit settlement audit',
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

Future<double> _drawerBalance(VentioDriftDatabase db) async {
  final row = await db.customSelect(
    "SELECT current_balance FROM cash_locations WHERE id = 'drawer-exp-settle'",
  ).getSingle();
  return (row.data['current_balance'] as num).toDouble();
}

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'credit expense disbursement uses its payable account and updates the remaining amount once',
    () async {
      final db = await _openDb();
      addTearDown(db.close);
      await _seedDrawer(db);
      final expense = _creditExpense();

      await AccountingService.recordExpenseOnCredit(expense);
      expect(
        (await AccountingService.readOutstandingCreditExpenseBalances())[
            expense.id],
        50,
      );

      final payableAccount =
          await AccountingService.resolveCreditExpensePayableAccount(expense.id);
      expect(payableAccount, isNotEmpty);
      final service = CashOperationService(
        db,
        authorization: TestBusinessSessionContext(),
      );

      Future<void> settle(double amount, String key) => service.withdrawal(
            cashLocationId: 'drawer-exp-settle',
            cashDrawerSessionId: 'shift-exp-settle',
            counterpartAccountId: payableAccount,
            amount: amount,
            notes: 'Expense credit settlement: ${expense.id}',
            createdBy: 'tester',
            createdByUserId: 'user-1',
            deviceId: 'dev-1',
            branchId: 'main',
            storeId: 'store-1',
            idempotencyKey: key,
          );

      const firstKey = 'expense-credit-settlement:expense-credit-settlement:dev-1:first';
      await settle(20, firstKey);
      await settle(20, firstKey);

      expect(await _drawerBalance(db), 80);
      expect(
        (await AccountingService.readOutstandingCreditExpenseBalances())[
            expense.id],
        30,
      );

      await settle(
        30,
        'expense-credit-settlement:expense-credit-settlement:dev-1:second',
      );
      expect(await _drawerBalance(db), 50);
      expect(
        (await AccountingService.readOutstandingCreditExpenseBalances())
            .containsKey(expense.id),
        isFalse,
      );

      final lines = await db.customSelect(
        '''
        SELECT jl.account_id, SUM(jl.debit) AS debit, SUM(jl.credit) AS credit
        FROM journal_lines jl
        JOIN journal_entries je ON je.id = jl.entry_id
        WHERE je.reference_type = 'cash_withdrawal'
          AND je.reference_id IN (
            SELECT id FROM cash_operations
            WHERE idempotency_key LIKE 'expense-credit-settlement:expense-credit-settlement:%'
          )
          AND je.status = 'posted' AND je.deleted_at = ''
        GROUP BY jl.account_id
        ''',
      ).get();
      expect(
        lines.any((row) =>
            row.data['account_id']?.toString() == payableAccount &&
            (row.data['debit'] as num).toDouble() == 50),
        isTrue,
      );
      expect(
        lines.any((row) =>
            row.data['account_id']?.toString() == 'acc_cash' &&
            (row.data['credit'] as num).toDouble() == 50),
        isTrue,
      );
    },
  );
}
