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
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/cash_ledger_transaction.dart';
import 'package:ventio/models/expense.dart';
import 'phase5_manufacturing_transfer_test.dart' as fixture;
import 'support/test_business_session_context.dart';

const _at = '2026-09-07T12:00:00.000Z';

Expense _draft(AppStore store, String id) {
  final now = DateTime.utc(2026, 9, 5, 9);
  return Expense(
    id: id,
    title: 'R4 failure probe',
    category: 'Occupancy',
    amount: 80,
    date: now,
    notes: 'M01 R4 failure atomicity',
    status: 'Draft',
    createdAt: now,
    updatedAt: now,
    deviceId: store.runtime.identity.deviceId,
    storeId: store.runtime.identity.storeId,
    branchId: store.runtime.identity.branchId,
    lastModifiedByDeviceId: store.runtime.identity.deviceId,
  );
}

Future<int> _rows(VentioDriftDatabase db, String sql) async =>
    (await db.customSelect(sql).getSingle()).read<int>('n');

Future<VentioDriftDatabase> _openRefundDb() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  await AccountingService.updateDefaultVatRatePercent(
    0,
    authorization: TestBusinessSessionContext(),
  );
  await db.customInsert('''
    INSERT INTO cash_locations
      (id, code, name, type, account_id, current_balance, created_at, updated_at,
       store_id, branch_id, device_id)
    VALUES ('r4-refund-drawer','R4-R','R4 refund drawer','cash_drawer','acc_cash',100,?,?,
            'store-1','main','dev-1')
  ''', variables: const <Variable<Object>>[
    Variable<String>(_at),
    Variable<String>(_at),
  ]);
  await db.customInsert('''
    INSERT INTO cash_drawer_sessions
      (id, drawer_no, cash_location_id, opened_at, status, opening_balance,
       expected_cash, store_id, branch_id)
    VALUES ('r4-refund-shift','R4-RS','r4-refund-drawer',?,'open',100,100,'store-1','main')
  ''', variables: const <Variable<Object>>[Variable<String>(_at)]);
  return db;
}

Future<void> _seedRefundExpense(VentioDriftDatabase db) async {
  final date = DateTime.utc(2026, 9, 7, 12);
  await AccountingService.recordExpense(Expense(
    id: 'r4-refund-expense',
    title: 'Refundable office expense',
    category: 'Office',
    amount: 80,
    date: date,
    notes: 'R4 overpayment fixture',
    status: 'Posted',
    createdAt: date,
    updatedAt: date,
    deviceId: 'dev-1',
    storeId: 'store-1',
    branchId: 'main',
    lastModifiedByDeviceId: 'dev-1',
  ));
  await CashLedgerService(db).append(CashLedgerTransaction(
    id: 'r4-refund-extra-paid',
    type: 'expense',
    direction: 'out',
    amount: 20,
    cashLocationId: 'r4-refund-drawer',
    cashDrawerSessionId: 'r4-refund-shift',
    referenceType: 'expense',
    referenceId: 'r4-refund-expense',
    referenceNumber: 'R4 extra expense payment',
    createdBy: 'tester',
    createdByUserId: 'user-1',
    deviceId: 'dev-1',
    branchId: 'main',
    storeId: 'store-1',
    idempotencyKey: 'expense:r4-refund-expense:extra-paid',
    occurredAt: DateTime.utc(2026, 9, 7, 12, 1),
  ));
  await db.customStatement(
    "UPDATE cash_locations SET current_balance=0 WHERE id='r4-refund-drawer'",
  );
  await db.customStatement(
    "UPDATE cash_drawer_sessions SET expected_cash=0 WHERE id='r4-refund-shift'",
  );
}

void main() {
  test('[AUD-T01C-W05-023] failed draft persistence leaves no SQLite or in-memory row',
      () async {
    final store = await fixture.readyPhase5SqliteStore();
    addTearDown(fixture.shutdownPhase5SqliteStoreForTesting);
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TRIGGER r4_abort_expense_draft
      BEFORE INSERT ON expenses
      WHEN NEW.id = 'r4-expense-create-fail'
      BEGIN SELECT RAISE(ABORT, 'R4 injected expense persistence failure'); END;
    ''');
    final syncBefore = store.sync.changes.length;
    await expectLater(
      store.commerce.addOrUpdateExpense(
        _draft(store, 'r4-expense-create-fail'),
      ),
      throwsA(anything),
    );

    expect(
      await _rows(db, "SELECT COUNT(*) AS n FROM expenses WHERE id='r4-expense-create-fail'"),
      0,
    );
    expect(
      store.commerce.expenses.any((expense) => expense.id == 'r4-expense-create-fail'),
      isFalse,
    );
    expect(
      store.sync.changes.skip(syncBefore).where(
        (change) => change.entityType == 'expense' &&
            change.entityId == 'r4-expense-create-fail',
      ),
      isEmpty,
    );
  });

  test('[AUD-T01C-W05-033] reversing a refund restores cash and preserves linked ledger and journal history',
      () async {
    final db = await _openRefundDb();
    addTearDown(() async {
      await db.close();
      SqliteMigrationManager.resetForTesting();
    });
    await _seedRefundExpense(db);
    final service = PaymentVoucherService(db);
    final amount = await service.refundExpenseCash(
      expenseId: 'r4-refund-expense',
      expenseTitle: 'Refund reverse',
      requestedAmount: 20,
      maxRefundAmount: 20,
      cashLocationId: 'r4-refund-drawer',
      cashDrawerSessionId: 'r4-refund-shift',
      refundKey: 'reverse',
    );
    expect(amount, 20);
    expect(
      (await db.customSelect(
        "SELECT current_balance FROM cash_locations WHERE id='r4-refund-drawer'",
      ).getSingle()).read<double>('current_balance'),
      20,
    );

    await CashReversalService(db).reverseReference(
      referenceType: 'expense_refund',
      referenceId: 'r4-refund-expense:reverse',
      reason: 'undo refund',
      createdBy: 'tester',
      createdByUserId: 'user-1',
      deviceId: 'dev-1',
      occurredAt: DateTime.utc(2026, 9, 7, 12, 2),
    );

    expect(
      (await db.customSelect(
        "SELECT current_balance FROM cash_locations WHERE id='r4-refund-drawer'",
      ).getSingle()).read<double>('current_balance'),
      0,
    );
    final ledger = await db.customSelect('''
      SELECT direction, amount, reversal_of_id FROM cash_ledger_transactions
      WHERE reference_type='expense_refund'
        AND reference_id='r4-refund-expense:reverse' AND deleted_at=''
      ORDER BY rowid
    ''').get();
    expect(ledger, hasLength(2));
    expect(ledger.fold<double>(0, (sum, row) => sum + row.read<double>('amount')), 40);
    expect(ledger.where((row) => row.read<String>('reversal_of_id').isNotEmpty), hasLength(1));

    final journals = await db.customSelect('''
      SELECT je.id, je.reversed_entry_id, jl.account_id, jl.debit, jl.credit
      FROM journal_entries je JOIN journal_lines jl ON jl.entry_id=je.id
      WHERE je.reference_type='expense_refund'
        AND je.reference_id='r4-refund-expense:reverse' AND je.status='posted'
      ORDER BY je.created_at, jl.line_no
    ''').get();
    expect(journals, hasLength(4));
    final original = journals.where((row) => row.read<String>('reversed_entry_id').isEmpty);
    final compensating = journals.where((row) => row.read<String>('reversed_entry_id').isNotEmpty);
    expect(original.map((row) => row.read<String>('id')).toSet(), hasLength(1));
    expect(compensating.map((row) => row.read<String>('reversed_entry_id')).toSet(),
        original.map((row) => row.read<String>('id')).toSet());
    expect(journals.fold<double>(0, (sum, row) => sum + row.read<double>('debit')), 40);
    expect(journals.fold<double>(0, (sum, row) => sum + row.read<double>('credit')), 40);
  });
}
