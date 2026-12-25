import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/expense.dart';

import 'support/test_business_session_context.dart';

Future<VentioDriftDatabase> _open() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  await AccountingService.updateDefaultVatRatePercent(
    0,
    authorization: TestBusinessSessionContext(),
  );
  return db;
}

Future<void> _seedDrawer(VentioDriftDatabase db) async {
  const at = '2044-05-19T00:00:00.000Z';
  await db.customInsert(
    '''
    INSERT INTO cash_locations
      (id, code, name, type, account_id, current_balance, created_at, updated_at,
       store_id, branch_id, device_id)
    VALUES ('m01-w2-settlement-drawer', 'M01-W2-SETTLE', 'M01 W2 Settlement Drawer',
      'cash_drawer', 'acc_cash', 100, ?, ?, 'store-1', 'main', 'device-1')
    ''',
    variables: const <Variable<Object>>[
      Variable<String>(at),
      Variable<String>(at),
    ],
  );
  await db.customInsert(
    '''
    INSERT INTO cash_drawer_sessions
      (id, drawer_no, cash_location_id, opened_at, status, opening_balance,
       expected_cash, store_id, branch_id)
    VALUES ('m01-w2-settlement-shift', 'M01-W2-SHIFT',
      'm01-w2-settlement-drawer', ?, 'open', 100, 100, 'store-1', 'main')
    ''',
    variables: const <Variable<Object>>[Variable<String>(at)],
  );
}

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'AUD-T01C-M01-W2-EXP008 credit expense settlement updates payable and cash once on same-key replay',
    () async {
      final db = await _open();
      addTearDown(db.close);
      await _seedDrawer(db);
      const expenseId = 'm01-w2-credit-expense-settlement';
      final expenseDate = DateTime.utc(2044, 5, 19, 9);
      await AccountingService.recordExpenseOnCredit(
        Expense(
          id: expenseId,
          title: 'M01 W2 credit expense settlement',
          category: 'General',
          amount: 47,
          date: expenseDate,
          notes: 'M01 W2 credit settlement fixture',
          status: 'Posted',
          createdAt: expenseDate,
          updatedAt: expenseDate,
          deviceId: 'device-1',
          storeId: 'store-1',
          branchId: 'main',
        ),
      );
      final payableAccount =
          await AccountingService.resolveCreditExpensePayableAccount(expenseId);
      expect(
        (await AccountingService.readOutstandingCreditExpenseBalances())[expenseId],
        47,
      );

      Future<void> settle() => CashOperationService(
            db,
            authorization: TestBusinessSessionContext(),
          ).withdrawal(
            cashLocationId: 'm01-w2-settlement-drawer',
            cashDrawerSessionId: 'm01-w2-settlement-shift',
            counterpartAccountId: payableAccount,
            amount: 19,
            notes: 'M01 W2 settlement of $expenseId',
            createdBy: 'M01 W2 audit',
            createdByUserId: 'm01-w2-user',
            deviceId: 'device-1',
            branchId: 'main',
            storeId: 'store-1',
            idempotencyKey: 'expense-credit-settlement:$expenseId:m01-w2-replay',
            date: DateTime.utc(2044, 5, 19, 12),
          );

      await settle();
      await settle();

      final outstanding =
          await AccountingService.readOutstandingCreditExpenseBalances();
      final cash = await db.customSelect(
        "SELECT current_balance FROM cash_locations "
        "WHERE id = 'm01-w2-settlement-drawer'",
      ).getSingle();
      final operationCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM cash_operations "
        "WHERE idempotency_key = 'expense-credit-settlement:"
        "$expenseId:m01-w2-replay' AND status = 'posted' AND deleted_at = ''",
      ).getSingle();
      final payableLines = await db.customSelect(
        '''
        SELECT jl.debit, jl.credit
        FROM journal_entries je
        INNER JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'cash_withdrawal'
          AND je.reference_id IN (
            SELECT id FROM cash_operations
            WHERE idempotency_key = 'expense-credit-settlement:$expenseId:m01-w2-replay'
          )
          AND jl.account_id = ? AND je.status = 'posted' AND je.deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(payableAccount)],
      ).get();

      expect(outstanding[expenseId], 28);
      expect((cash.read<num>('current_balance')).toDouble(), 81);
      expect(operationCount.read<int>('count'), 1);
      expect(payableLines, hasLength(1));
      expect((payableLines.single.read<num>('debit')).toDouble(), 19);
      expect((payableLines.single.read<num>('credit')).toDouble(), 0);
    },
  );
}
