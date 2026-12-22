import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/expense.dart';
import 'support/test_business_session_context.dart';

// Expected values below are calculated from the fixture contract: 100 opening
// cash, an expense of 37.25, and explicit payment allocations. They are not
// obtained from the posting or settlement implementation.
const _now = '2026-09-03T10:00:00.000Z';

Future<VentioDriftDatabase> _open() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  await AccountingService.updateDefaultVatRatePercent(0,
      authorization: TestBusinessSessionContext());
  return db;
}

Future<void> _drawer(VentioDriftDatabase db, {double opening = 100}) async {
  await db.customInsert('''
    INSERT INTO cash_locations
      (id, code, name, type, account_id, current_balance, created_at, updated_at,
       store_id, branch_id, device_id)
    VALUES ('w05-drawer', 'W05-D', 'W05 drawer', 'cash_drawer', 'acc_cash',
      ?, ?, ?, 'store-1', 'main', 'dev-1')
  ''', variables: <Variable<Object>>[
    Variable<double>(opening), const Variable<String>(_now), const Variable<String>(_now),
  ]);
  await db.customInsert('''
    INSERT INTO cash_drawer_sessions
      (id, drawer_no, cash_location_id, opened_at, status, opening_balance,
       expected_cash, store_id, branch_id)
    VALUES ('w05-shift', 'W05-S', 'w05-drawer', ?, 'open', ?, ?, 'store-1', 'main')
  ''', variables: <Variable<Object>>[
    const Variable<String>(_now), Variable<double>(opening), Variable<double>(opening),
  ]);
}

Expense _expense(String id, {double amount = 37.25, String title = 'Office supplies', String status = 'Posted'}) {
  final at = DateTime.utc(2026, 9, 3, 10);
  return Expense(
    id: id, title: title, category: 'Office', amount: amount, date: at,
    notes: 'W05 isolated behavioral fixture', status: status, createdAt: at,
    updatedAt: at, deviceId: 'dev-1', syncStatus: 'pending', storeId: 'store-1',
    branchId: 'main', version: 1, lastModifiedByDeviceId: 'dev-1',
  );
}

Future<double> _balance(VentioDriftDatabase db) async =>
    (await db.customSelect("SELECT current_balance FROM cash_locations WHERE id='w05-drawer'")
        .getSingle()).read<double>('current_balance');

Future<int> _count(VentioDriftDatabase db, String sql) async =>
    (await db.customSelect(sql).getSingle()).read<int>('n');

Future<List<Map<String, Object?>>> _postedExpenseLines(VentioDriftDatabase db, String id) async {
  final rows = await db.customSelect('''
    SELECT jl.account_id, jl.debit, jl.credit FROM journal_lines jl
    JOIN journal_entries je ON je.id=jl.entry_id
    WHERE je.reference_type='expense' AND je.reference_id=? AND je.status='posted'
      AND je.deleted_at='' ORDER BY jl.line_no
  ''', variables: <Variable<Object>>[Variable<String>(id)]).get();
  return rows.map((r) => Map<String, Object?>.from(r.data)).toList();
}

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test('[AUD-T01C-W05-001] expense rejects zero, negative, NaN and infinity without writes', () async {
    final db = await _open(); addTearDown(db.close); await _drawer(db);
    for (final value in <double>[0, -0.01, double.nan, double.infinity]) {
      await expectLater(AccountingService.recordExpense(_expense('bad-${value.isNaN ? 'nan' : value}', amount: value)), throwsA(anything));
    }
    expect(await _balance(db), 100);
    expect(await _count(db, "SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense'"), 0);
    expect(await _count(db, "SELECT COUNT(*) n FROM cash_operations WHERE id LIKE '%bad-%'"), 0);
  });

  test('[AUD-T01C-W05-002] cash post is one durable journal and cash movement under concurrent replay', () async {
    final db = await _open(); addTearDown(db.close); await _drawer(db);
    final expense = _expense('w05-post-once');
    await Future.wait(<Future<void>>[
      AccountingService.recordExpense(expense), AccountingService.recordExpense(expense),
    ]);
    expect(await _balance(db), 62.75);
    expect(await _count(db, "SELECT COUNT(*) n FROM cash_operations WHERE idempotency_key='expense:w05-post-once'"), 1);
    expect(await _count(db, "SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-post-once' AND deleted_at=''"), 1);
    final lines = await _postedExpenseLines(db, expense.id);
    expect(lines.fold<double>(0, (s, r) => s + (r['debit'] as num).toDouble()), 37.25);
    expect(lines.fold<double>(0, (s, r) => s + (r['credit'] as num).toDouble()), 37.25);
  });

  test('[AUD-T01C-W05-003] failed accounting ledger write leaves no partial expense payment', () async {
    final db = await _open(); addTearDown(db.close); await _drawer(db);
    await db.customStatement('''CREATE TRIGGER w05_reject_expense_ledger BEFORE INSERT ON account_transactions
      WHEN NEW.id='w05-post-fail-expense-debit' BEGIN SELECT RAISE(ABORT,'W05 injected failure'); END;''');
    await expectLater(AccountingService.recordExpense(_expense('w05-post-fail')), throwsA(anything));
    expect(await _balance(db), 100);
    expect(await _count(db, "SELECT COUNT(*) n FROM expenses WHERE id='w05-post-fail'"), 0);
    expect(await _count(db, "SELECT COUNT(*) n FROM journal_entries WHERE reference_id='w05-post-fail'"), 0);
    expect(await _count(db, "SELECT COUNT(*) n FROM cash_operations WHERE idempotency_key='expense:w05-post-fail'"), 0);
  });

  test('[AUD-T01C-W05-004] partial payment independently divides expense and payable', () async {
    final db = await _open(); addTearDown(db.close); await _drawer(db);
    await AccountingService.recordExpense(_expense('w05-partial'), cashPaidAmount: 12.10);
    expect(await _balance(db), 87.90);
    final payable = await AccountingService.resolveAccountRole('accounts_payable');
    final lines = await _postedExpenseLines(db, 'w05-partial');
    expect(lines.length, 3);
    expect(lines.where((r) => r['account_id'] == payable).fold<double>(0, (s, r) => s + (r['credit'] as num).toDouble()), 25.15);
    expect(lines.where((r) => r['account_id'] == 'acc_cash').fold<double>(0, (s, r) => s + (r['credit'] as num).toDouble()), 12.10);
    expect((await AccountingService.readOutstandingCreditExpenseBalances())['w05-partial'], 25.15);
  });

  test('[AUD-T01C-W05-005] exact credit settlement retry persists one withdrawal and leaves the expected balance', () async {
    final db = await _open(); addTearDown(db.close); await _drawer(db);
    await AccountingService.recordExpenseOnCredit(_expense('w05-credit'));
    final payable = await AccountingService.resolveCreditExpensePayableAccount('w05-credit');
    final service = CashOperationService(db, authorization: TestBusinessSessionContext());
    Future<void> pay() => service.withdrawal(cashLocationId: 'w05-drawer', cashDrawerSessionId: 'w05-shift',
      counterpartAccountId: payable, amount: 15, notes: 'W05 settlement', createdBy: 'tester',
      createdByUserId: 'user-1', deviceId: 'dev-1', branchId: 'main', storeId: 'store-1',
      idempotencyKey: 'w05-credit-settle-15');
    await pay(); await pay();
    expect(await _balance(db), 85);
    expect((await AccountingService.readOutstandingCreditExpenseBalances())['w05-credit'], 22.25);
    expect(await _count(db, "SELECT COUNT(*) n FROM cash_operations WHERE idempotency_key='w05-credit-settle-15'"), 1);
  });

  test('[AUD-T01C-W05-006] settlement over available credit is rejected without reducing drawer cash', () async {
    final db = await _open(); addTearDown(db.close); await _drawer(db);
    await AccountingService.recordExpenseOnCredit(_expense('w05-cap', amount: 10));
    final payable = await AccountingService.resolveCreditExpensePayableAccount('w05-cap');
    final service = CashOperationService(db, authorization: TestBusinessSessionContext());
    await expectLater(service.withdrawal(cashLocationId: 'w05-drawer', cashDrawerSessionId: 'w05-shift',
      counterpartAccountId: payable, amount: 10.01, notes: 'too much', createdBy: 'tester',
      createdByUserId: 'user-1', deviceId: 'dev-1', branchId: 'main', storeId: 'store-1',
      idempotencyKey: 'w05-credit-over-cap'), throwsA(anything));
    expect(await _balance(db), 100);
    expect((await AccountingService.readOutstandingCreditExpenseBalances())['w05-cap'], 10);
  });

  test('[AUD-T01C-W05-007] cancel reverses a posted cash expense once and preserves original plus inverse audit rows', () async {
    final db = await _open(); addTearDown(db.close); await _drawer(db);
    await AccountingService.recordExpense(_expense('w05-cancel'));
    final reversal = CashReversalService(db);
    final first = await reversal.reverseReference(referenceType: 'expense', referenceId: 'w05-cancel',
      reason: 'cancel fixture', createdBy: 'tester', createdByUserId: 'user-1', deviceId: 'dev-1',
      occurredAt: DateTime.utc(2026, 9, 3, 10, 1));
    final second = await reversal.reverseReference(referenceType: 'expense', referenceId: 'w05-cancel',
      reason: 'cancel fixture retry', createdBy: 'tester', createdByUserId: 'user-1', deviceId: 'dev-1',
      occurredAt: DateTime.utc(2026, 9, 3, 10, 2));
    expect(first, greaterThan(0)); expect(second, 0); expect(await _balance(db), 100);
    expect(await _count(db, "SELECT COUNT(*) n FROM cash_ledger_transactions WHERE reference_type='expense' AND reference_id='w05-cancel'"), 2);
    expect(await _count(db, "SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-cancel' AND status='posted'"), 2);
  });

  test('[AUD-T01C-W05-009] posted expense and cash balance survive closing and reopening the SQLite file', () async {
    final directory = await Directory.systemTemp.createTemp('w05-expense-restart-');
    addTearDown(() async { if (await directory.exists()) await directory.delete(recursive: true); });
    final file = File('${directory.path}/business.sqlite');
    final db = VentioDriftDatabase(NativeDatabase(file));
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
    await AccountingService.updateDefaultVatRatePercent(0, authorization: TestBusinessSessionContext());
    await _drawer(db);
    await AccountingService.recordExpense(_expense('w05-restart'));
    expect(await _balance(db), 62.75);
    await db.close();
    SqliteMigrationManager.resetForTesting();

    final reopened = VentioDriftDatabase(NativeDatabase(file));
    addTearDown(reopened.close);
    await reopened.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(reopened);
    expect(await _balance(reopened), 62.75);
    final row = await reopened.customSelect("SELECT expense_status FROM expenses WHERE id='w05-restart'").getSingle();
    expect(row.read<String>('expense_status'), 'Posted');
    expect(await _count(reopened, "SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-restart' AND status='posted'"), 1);
  });

  test('[AUD-T01C-W05-080] credit expense settlement marks its durable cash ledger row for sync', () async {
    final db=await _open(); addTearDown(db.close); await _drawer(db);
    await AccountingService.recordExpenseOnCredit(_expense('w05-settle-sync',amount:20));
    final payable=await AccountingService.resolveCreditExpensePayableAccount('w05-settle-sync');
    await CashOperationService(db,authorization:TestBusinessSessionContext()).withdrawal(cashLocationId:'w05-drawer',cashDrawerSessionId:'w05-shift',
      counterpartAccountId:payable,amount:5,notes:'sync state',createdBy:'tester',createdByUserId:'user-1',deviceId:'dev-1',branchId:'main',storeId:'store-1',
      idempotencyKey:'w05-settle-sync-key');
    expect(await _count(db,"SELECT COUNT(*) n FROM cash_ledger_transactions WHERE idempotency_key='w05-settle-sync-key:ledger' AND sync_status='pending'"),1);
    expect(await _count(db,"SELECT COUNT(*) n FROM cash_operations WHERE idempotency_key='w05-settle-sync-key' AND status='posted'"),1);
  });

  test('[AUD-T01C-W05-008] non-posted expense status does not create accounting or cash effects', () async {
    final db = await _open(); addTearDown(db.close); await _drawer(db);
    await AccountingService.recordExpense(_expense('w05-draft', status: 'Draft'));
    expect(await _balance(db), 100);
    expect(await _count(db, "SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-draft'"), 0);
    expect(await _count(db, "SELECT COUNT(*) n FROM cash_operations WHERE idempotency_key='expense:w05-draft'"), 0);
  });
}
