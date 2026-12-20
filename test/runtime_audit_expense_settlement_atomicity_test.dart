import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/test_business_session_context.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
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
    VALUES ('drawer-r22', 'DRAW-R22', 'R22 Expense Drawer',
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
    VALUES ('shift-r22', 'SHIFT-R22', 'drawer-r22',
            ?, 'open', 100, 100, 'store-1', 'main')
    ''',
    variables: const <Variable<Object>>[Variable<String>(now)],
  );
}

Expense _creditExpense(String id) {
  final at = DateTime.utc(2026, 8, 20, 0, 5);
  return Expense(
    id: id,
    title: 'R22 credit expense $id',
    category: 'General',
    amount: 50,
    date: at,
    notes: 'R22 isolated expense settlement fixture',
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

CashOperationService _cashService(VentioDriftDatabase database) =>
    CashOperationService(
      database,
      authorization: TestBusinessSessionContext(),
    );

Future<void> _withdrawForExpense(
  CashOperationService service, {
  required String expenseId,
  required String payableAccount,
  required double amount,
  required String idempotencyKey,
}) async {
  await service.withdrawal(
    cashLocationId: 'drawer-r22',
    cashDrawerSessionId: 'shift-r22',
    counterpartAccountId: payableAccount,
    amount: amount,
    notes: 'Expense credit settlement: $expenseId',
    createdBy: 'r22-audit',
    createdByUserId: 'user-1',
    deviceId: 'dev-1',
    branchId: 'main',
    storeId: 'store-1',
    idempotencyKey: idempotencyKey,
    date: DateTime.utc(2026, 8, 20, 12),
  );
}

Future<double> _drawerBalance(VentioDriftDatabase database) async {
  final row = await database.customSelect(
    "SELECT current_balance FROM cash_locations WHERE id = 'drawer-r22'",
  ).getSingle();
  return (row.data['current_balance'] as num).toDouble();
}

Future<double> _settledAmount(
  VentioDriftDatabase database,
  String expenseId,
) async {
  final row = await database.customSelect(
    '''
    SELECT COALESCE(SUM(amount), 0) AS settled
    FROM cash_operations
    WHERE idempotency_key LIKE ? AND status = 'posted' AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[
      Variable<String>('expense-credit-settlement:$expenseId:%'),
    ],
  ).getSingle();
  return (row.data['settled'] as num).toDouble();
}

Future<int> _cashOperationCount(
  VentioDriftDatabase database,
  String key,
) async {
  final row = await database.customSelect(
    '''
    SELECT COUNT(*) AS c
    FROM cash_operations
    WHERE idempotency_key = ? AND status = 'posted' AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).getSingle();
  return (row.data['c'] as num).toInt();
}

Future<({double debit, double credit})> _settlementJournalTotals(
  VentioDriftDatabase database,
  String expenseId,
  String accountId,
) async {
  final row = await database.customSelect(
    '''
    SELECT COALESCE(SUM(jl.debit), 0) AS debit,
           COALESCE(SUM(jl.credit), 0) AS credit
    FROM journal_entries je
    INNER JOIN journal_lines jl ON jl.entry_id = je.id
    WHERE je.reference_type = 'cash_withdrawal'
      AND je.status = 'posted' AND je.deleted_at = ''
      AND je.reference_id IN (
        SELECT id FROM cash_operations
        WHERE idempotency_key LIKE 'expense-credit-settlement:' || ? || ':%'
      )
      AND jl.account_id = ?
    ''',
    variables: <Variable<Object>>[
      Variable<String>(expenseId),
      Variable<String>(accountId),
    ],
  ).getSingle();
  return (
    debit: (row.data['debit'] as num).toDouble(),
    credit: (row.data['credit'] as num).toDouble(),
  );
}

Future<Object?> _attempt(Future<void> Function() action) async {
  try {
    await action();
    return null;
  } catch (error) {
    return error;
  }
}

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'concurrent withdrawals from stale expense selections never exceed payable',
    () async {
      final database = await _openDatabase();
      addTearDown(database.close);
      await _seedDrawer(database);
      const expenseId = 'r22-concurrent-credit-expense';
      final expense = _creditExpense(expenseId);
      await AccountingService.recordExpenseOnCredit(expense);

      final selectedOutstanding =
          (await AccountingService.readOutstandingCreditExpenseBalances())[
              expenseId];
      expect(selectedOutstanding, 50);
      final payableAccount =
          await AccountingService.resolveCreditExpensePayableAccount(expenseId);
      final service = _cashService(database);
      final attempts = await Future.wait<Object?>(<Future<Object?>>[
        _attempt(
          () => _withdrawForExpense(
            service,
            expenseId: expenseId,
            payableAccount: payableAccount,
            amount: 40,
            idempotencyKey: 'expense-credit-settlement:$expenseId:race-a',
          ),
        ),
        _attempt(
          () => _withdrawForExpense(
            service,
            expenseId: expenseId,
            payableAccount: payableAccount,
            amount: 40,
            idempotencyKey: 'expense-credit-settlement:$expenseId:race-b',
          ),
        ),
      ]);

      expect(attempts.any((result) => result == null), isTrue);
      final settled = await _settledAmount(database, expenseId);
      expect(settled, lessThanOrEqualTo(selectedOutstanding!));
      final remaining =
          (await AccountingService.readOutstandingCreditExpenseBalances())[
              expenseId] ??
          0;
      expect(remaining, closeTo(selectedOutstanding - settled, 0.000001));
      expect(await _drawerBalance(database), closeTo(100 - settled, 0.000001));

      final payableTotals = await _settlementJournalTotals(
        database,
        expenseId,
        payableAccount,
      );
      final cashTotals = await _settlementJournalTotals(
        database,
        expenseId,
        'acc_cash',
      );
      expect(payableTotals.debit, closeTo(settled, 0.000001));
      expect(payableTotals.credit, 0);
      expect(cashTotals.debit, 0);
      expect(cashTotals.credit, closeTo(settled, 0.000001));
    },
  );

  test(
    'a cancelled credit expense cannot be settled through generic withdrawal',
    () async {
      final database = await _openDatabase();
      addTearDown(database.close);
      await _seedDrawer(database);
      const expenseId = 'r22-cancelled-credit-expense';
      final expense = _creditExpense(expenseId);
      await AccountingService.recordExpenseOnCredit(expense);
      final payableAccount =
          await AccountingService.resolveCreditExpensePayableAccount(expenseId);

      await AccountingService.reverseEntryForReference(
        referenceType: 'expense',
        referenceId: expenseId,
        reason: 'R22 cancelled-expense fixture',
        adjustCashLocationBalance: false,
      );
      await database.customUpdate(
        '''
        UPDATE expenses
        SET expense_status = 'cancelled', updated_at = ?
        WHERE id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>(DateTime.now().toUtc().toIso8601String()),
          Variable<String>(expenseId),
        ],
      );

      expect(
        (await AccountingService.readOutstandingCreditExpenseBalances())
            .containsKey(expenseId),
        isFalse,
      );
      final operationKey =
          'expense-credit-settlement:$expenseId:after-cancel';
      await expectLater(
        _withdrawForExpense(
          _cashService(database),
          expenseId: expenseId,
          payableAccount: payableAccount,
          amount: 20,
          idempotencyKey: operationKey,
        ),
        throwsA(isA<StateError>()),
      );

      expect(await _cashOperationCount(database, operationKey), 0);
      expect(await _drawerBalance(database), 100);
      final cancelled = await database.customSelect(
        'SELECT expense_status FROM expenses WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(expenseId)],
      ).getSingle();
      expect(cancelled.data['expense_status'], 'cancelled');
      final payableHistory = await database.customSelect(
        '''
        SELECT COALESCE(SUM(jl.debit), 0) AS debit,
               COALESCE(SUM(jl.credit), 0) AS credit
        FROM journal_entries je
        INNER JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type IN ('expense', 'expense_reversal')
          AND je.reference_id = ? AND je.status = 'posted'
          AND je.deleted_at = '' AND jl.account_id = ?
        ''',
        variables: <Variable<Object>>[
          Variable<String>(expenseId),
          Variable<String>(payableAccount),
        ],
      ).getSingle();
      expect(
        (payableHistory.data['debit'] as num).toDouble(),
        (payableHistory.data['credit'] as num).toDouble(),
      );
    },
  );
}
