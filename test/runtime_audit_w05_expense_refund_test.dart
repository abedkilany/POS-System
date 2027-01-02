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

const _at = '2026-09-07T12:00:00.000Z';

Future<VentioDriftDatabase> _open({File? file, bool seedDrawer = true}) async {
  final db = VentioDriftDatabase(file == null ? NativeDatabase.memory() : NativeDatabase(file));
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  await AccountingService.updateDefaultVatRatePercent(0, authorization: TestBusinessSessionContext());
  if (seedDrawer) {
    await db.customInsert('''INSERT INTO cash_locations
      (id, code, name, type, account_id, current_balance, created_at, updated_at, store_id, branch_id, device_id)
      VALUES ('w05-refund-drawer','W05-R','W05 refund drawer','cash_drawer','acc_cash',100,?,?, 'store-1','main','dev-1')''',
      variables: const <Variable<Object>>[Variable<String>(_at), Variable<String>(_at)]);
    await db.customInsert('''INSERT INTO cash_drawer_sessions
      (id, drawer_no, cash_location_id, opened_at, status, opening_balance, expected_cash, store_id, branch_id)
      VALUES ('w05-refund-shift','W05-RS','w05-refund-drawer',?,'open',100,100,'store-1','main')''',
      variables: const <Variable<Object>>[Variable<String>(_at)]);
  }
  return db;
}

Expense _expense(String id) {
  final date = DateTime.utc(2026, 9, 7, 12);
  return Expense(id: id, title: 'Refundable office expense', category: 'Office', amount: 80,
    date: date, notes: 'W05 overpayment fixture', status: 'Posted', createdAt: date, updatedAt: date,
    deviceId: 'dev-1', storeId: 'store-1', branchId: 'main', lastModifiedByDeviceId: 'dev-1');
}

Future<void> _seedOverpayment(VentioDriftDatabase db, String id) async {
  await AccountingService.recordExpense(_expense(id));
  await CashLedgerService(db).append(CashLedgerTransaction(
    id: '$id-extra-paid', type: 'expense', direction: 'out', amount: 20,
    cashLocationId: 'w05-refund-drawer', cashDrawerSessionId: 'w05-refund-shift',
    referenceType: 'expense', referenceId: id, referenceNumber: 'Extra expense payment',
    createdBy: 'tester', createdByUserId: 'user-1', deviceId: 'dev-1', branchId: 'main',
    storeId: 'store-1', idempotencyKey: 'expense:$id:extra-paid', occurredAt: DateTime.utc(2026, 9, 7, 12, 1)));
  await db.customStatement("UPDATE cash_locations SET current_balance=0 WHERE id='w05-refund-drawer'");
  await db.customStatement("UPDATE cash_drawer_sessions SET expected_cash=0 WHERE id='w05-refund-shift'");
}

Future<int> _count(VentioDriftDatabase db, String sql) async =>
  (await db.customSelect(sql).getSingle()).read<int>('n');
Future<double> _cash(VentioDriftDatabase db) async =>
  (await db.customSelect("SELECT current_balance FROM cash_locations WHERE id='w05-refund-drawer'").getSingle()).read<double>('current_balance');

void main() {
  tearDown(SqliteMigrationManager.resetForTesting);

  test('[AUD-T01C-W05-029] expense refund is capped at independent cash overpayment and posts opposite accounting lines', () async {
    final db = await _open(); addTearDown(db.close); await _seedOverpayment(db, 'w05-refund-cap');
    final service = PaymentVoucherService(db);
    expect(await service.refundableCashForExpense('w05-refund-cap', maxRefundAmount: 20), 20);
    final refunded = await service.refundExpenseCash(expenseId: 'w05-refund-cap', expenseTitle: 'Refundable office expense',
      requestedAmount: 27, maxRefundAmount: 20, cashLocationId: 'w05-refund-drawer', cashDrawerSessionId: 'w05-refund-shift',
      createdBy: 'tester', createdByUserId: 'user-1', deviceId: 'dev-1', branchId: 'main', storeId: 'store-1', refundKey: 'cap');
    expect(refunded, 20); expect(await _cash(db), 20);
    expect(await _count(db, "SELECT COUNT(*) n FROM cash_ledger_transactions WHERE type='expense_refund' AND reference_id='w05-refund-cap:cap' AND amount=20"), 1);
    final lines = await db.customSelect("SELECT jl.account_id,jl.debit,jl.credit FROM journal_lines jl JOIN journal_entries je ON je.id=jl.entry_id WHERE je.reference_type='expense_refund' AND je.reference_id='w05-refund-cap:cap' AND je.status='posted'").get();
    expect(lines.length, 2);
    expect(lines.fold<double>(0,(s,r)=>s+(r.data['debit'] as num).toDouble()),20);
    expect(lines.fold<double>(0,(s,r)=>s+(r.data['credit'] as num).toDouble()),20);
    expect(lines.where((r)=>(r.data['debit'] as num).toDouble()>0).single.data['account_id'], 'acc_cash');
  });

  test('[AUD-T01C-W05-030] refund request with nonpositive amount has no cash or journal effect', () async {
    final db = await _open(); addTearDown(db.close); await _seedOverpayment(db, 'w05-refund-invalid');
    final service = PaymentVoucherService(db);
    expect(await service.refundExpenseCash(expenseId:'w05-refund-invalid',expenseTitle:'Invalid refund',requestedAmount:0,
      maxRefundAmount:20,cashLocationId:'w05-refund-drawer',cashDrawerSessionId:'w05-refund-shift',refundKey:'zero'),0);
    expect(await _cash(db),0);
    expect(await _count(db,"SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense_refund' AND reference_id='w05-refund-invalid:zero'"),0);
  });

  test('[AUD-T01C-W05-031] repeating the same refund key returns one committed refund', () async {
    final db = await _open(); addTearDown(db.close); await _seedOverpayment(db, 'w05-refund-retry');
    final service = PaymentVoucherService(db);
    Future<double> refund() => service.refundExpenseCash(expenseId:'w05-refund-retry',expenseTitle:'Refund retry',requestedAmount:15,
      maxRefundAmount:20,cashLocationId:'w05-refund-drawer',cashDrawerSessionId:'w05-refund-shift',refundKey:'same-key');
    expect(await refund(),15); expect(await refund(),15);
    expect(await _cash(db),15);
    expect(await _count(db,"SELECT COUNT(*) n FROM cash_ledger_transactions WHERE idempotency_key='expense_refund:w05-refund-retry:same-key'"),1);
    expect(await _count(db,"SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense_refund' AND reference_id='w05-refund-retry:same-key' AND status='posted'"),1);
    await expectLater(
      service.refundExpenseCash(
        expenseId: 'w05-refund-retry',
        expenseTitle: 'Refund retry',
        requestedAmount: 10,
        maxRefundAmount: 20,
        cashLocationId: 'w05-refund-drawer',
        cashDrawerSessionId: 'w05-refund-shift',
        refundKey: 'same-key',
      ),
      throwsStateError,
    );
    expect(await _cash(db),15);
    expect(await _count(db,"SELECT COUNT(*) n FROM settings WHERE key LIKE 'expense_refund_intent_v1_%'"),1);
  });

  test('[AUD-T01C-W05-082] distinct concurrent refund intents cannot exceed the overpayment cap', () async {
    final db = await _open(); addTearDown(db.close); await _seedOverpayment(db, 'w05-refund-distinct-cap');
    final service = PaymentVoucherService(db);
    Future<double> refund(String key) => service.refundExpenseCash(
      expenseId: 'w05-refund-distinct-cap',
      expenseTitle: 'Distinct refund intents',
      requestedAmount: 20,
      maxRefundAmount: 20,
      cashLocationId: 'w05-refund-drawer',
      cashDrawerSessionId: 'w05-refund-shift',
      refundKey: key,
    );
    final results = await Future.wait(<Future<double>>[
      refund('distinct-a'),
      refund('distinct-b'),
    ]);
    expect(results, containsAll(<double>[20, 0]));
    expect(await _cash(db),20);
    expect(await _count(db,"SELECT COUNT(*) n FROM cash_ledger_transactions WHERE type='expense_refund' AND reference_id LIKE 'w05-refund-distinct-cap:%'"),1);
    expect(await _count(db,"SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense_refund' AND reference_id LIKE 'w05-refund-distinct-cap:%' AND status='posted'"),1);
  });

  test('[AUD-T01C-W05-032] refund journal and ledger roll back together when refund ledger insert fails', () async {
    final db = await _open(); addTearDown(db.close); await _seedOverpayment(db, 'w05-refund-fail');
    await db.customStatement('''CREATE TRIGGER w05_abort_refund BEFORE INSERT ON cash_ledger_transactions
      WHEN NEW.idempotency_key='expense_refund:w05-refund-fail:fail' BEGIN SELECT RAISE(ABORT,'W05 injected refund failure'); END;''');
    final service = PaymentVoucherService(db);
    await expectLater(service.refundExpenseCash(expenseId:'w05-refund-fail',expenseTitle:'Refund failure',requestedAmount:20,
      maxRefundAmount:20,cashLocationId:'w05-refund-drawer',cashDrawerSessionId:'w05-refund-shift',refundKey:'fail'),throwsA(anything));
    expect(await _cash(db),0);
    expect(await _count(db,"SELECT COUNT(*) n FROM cash_ledger_transactions WHERE type='expense_refund' AND reference_id='w05-refund-fail:fail'"),0);
    expect(await _count(db,"SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense_refund' AND reference_id='w05-refund-fail:fail'"),0);
  });

  test('[AUD-T01C-W05-034] concurrent retries of one refund key preserve a single capped refund', () async {
    final db = await _open(); addTearDown(db.close); await _seedOverpayment(db, 'w05-refund-race');
    final service = PaymentVoucherService(db);
    Future<double> refund() => service.refundExpenseCash(expenseId:'w05-refund-race',expenseTitle:'Refund race',requestedAmount:20,
      maxRefundAmount:20,cashLocationId:'w05-refund-drawer',cashDrawerSessionId:'w05-refund-shift',refundKey:'race');
    final results = await Future.wait(<Future<double>>[refund(), refund()]);
    expect(results, everyElement(20));
    expect(await _cash(db),20);
    expect(await _count(db,"SELECT COUNT(*) n FROM cash_ledger_transactions WHERE idempotency_key='expense_refund:w05-refund-race:race'"),1);
  });

  test('[AUD-T01C-W05-035] refund ledger and journal survive reopening the SQLite file', () async {
    final directory = await Directory.systemTemp.createTemp('w05-refund-restart-');
    addTearDown(() async { if (await directory.exists()) await directory.delete(recursive: true); });
    final file = File('${directory.path}/business.sqlite');
    final db = await _open(file:file); await _seedOverpayment(db, 'w05-refund-restart');
    await PaymentVoucherService(db).refundExpenseCash(expenseId:'w05-refund-restart',expenseTitle:'Refund restart',requestedAmount:20,
      maxRefundAmount:20,cashLocationId:'w05-refund-drawer',cashDrawerSessionId:'w05-refund-shift',refundKey:'restart');
    await db.close(); SqliteMigrationManager.resetForTesting();
    final reopened = await _open(file:file,seedDrawer:false); addTearDown(reopened.close);
    expect(await _cash(reopened),20);
    expect(await _count(reopened,"SELECT COUNT(*) n FROM cash_ledger_transactions WHERE idempotency_key='expense_refund:w05-refund-restart:restart'"),1);
    expect(await _count(reopened,"SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense_refund' AND reference_id='w05-refund-restart:restart' AND status='posted'"),1);
  });

  test('[AUD-T01C-W05-047] capped refund amount is derived independently from paid cash minus expense', () async {
    final db = await _open(); addTearDown(db.close); await _seedOverpayment(db, 'w05-refund-math');
    final amount = await PaymentVoucherService(db).refundExpenseCash(expenseId:'w05-refund-math',expenseTitle:'Math',requestedAmount:50,
      maxRefundAmount:20,cashLocationId:'w05-refund-drawer',cashDrawerSessionId:'w05-refund-shift',refundKey:'math');
    expect(amount, 20);
    expect(await _cash(db), 20);
  });

  test('[AUD-T01C-W05-048] capped refund writes one durable ledger and journal pair', () async {
    final db = await _open(); addTearDown(db.close); await _seedOverpayment(db, 'w05-refund-rows');
    await PaymentVoucherService(db).refundExpenseCash(expenseId:'w05-refund-rows',expenseTitle:'Rows',requestedAmount:20,
      maxRefundAmount:20,cashLocationId:'w05-refund-drawer',cashDrawerSessionId:'w05-refund-shift',refundKey:'rows');
    expect(await _count(db,"SELECT COUNT(*) n FROM cash_ledger_transactions WHERE idempotency_key='expense_refund:w05-refund-rows:rows' AND amount=20"),1);
    expect(await _count(db,"SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense_refund' AND reference_id='w05-refund-rows:rows' AND status='posted'"),1);
  });

  test('[AUD-T01C-W05-049] refund credits the original expense account and restores cash', () async {
    final db = await _open(); addTearDown(db.close); await _seedOverpayment(db, 'w05-refund-cross');
    final original = await db.customSelect("SELECT jl.account_id FROM journal_lines jl JOIN journal_entries je ON je.id=jl.entry_id WHERE je.reference_type='expense' AND je.reference_id='w05-refund-cross' AND jl.debit>0 AND je.status='posted'").getSingle();
    await PaymentVoucherService(db).refundExpenseCash(expenseId:'w05-refund-cross',expenseTitle:'Cross module',requestedAmount:20,
      maxRefundAmount:20,cashLocationId:'w05-refund-drawer',cashDrawerSessionId:'w05-refund-shift',refundKey:'cross');
    final refunded = await db.customSelect("SELECT jl.account_id,jl.debit,jl.credit FROM journal_lines jl JOIN journal_entries je ON je.id=jl.entry_id WHERE je.reference_type='expense_refund' AND je.reference_id='w05-refund-cross:cross' AND je.status='posted'").get();
    expect(refunded.where((r)=>r.data['account_id']==original.data['account_id']&&(r.data['credit'] as num).toDouble()==20).length,1);
    expect(refunded.where((r)=>r.data['account_id']=='acc_cash'&&(r.data['debit'] as num).toDouble()==20).length,1);
    expect(await _cash(db),20);
  });

  test('[AUD-T01C-W05-081] posted expense refund stores a pending sync ledger row', () async {
    final db=await _open(); addTearDown(db.close); await _seedOverpayment(db,'w05-refund-sync');
    await PaymentVoucherService(db).refundExpenseCash(expenseId:'w05-refund-sync',expenseTitle:'Refund sync',requestedAmount:10,
      maxRefundAmount:20,cashLocationId:'w05-refund-drawer',cashDrawerSessionId:'w05-refund-shift',refundKey:'sync');
    expect(await _count(db,"SELECT COUNT(*) n FROM cash_ledger_transactions WHERE idempotency_key='expense_refund:w05-refund-sync:sync' AND sync_status='pending'"),1);
    expect(await _count(db,"SELECT COUNT(*) n FROM journal_entries WHERE reference_type='expense_refund' AND reference_id='w05-refund-sync:sync' AND status='posted'"),1);
  });

  test('[AUD-T01C-W05-033] reversing a refund restores drawer cash and retains refund audit rows', () async {
    final db = await _open(); addTearDown(db.close); await _seedOverpayment(db, 'w05-refund-reverse');
    final service = PaymentVoucherService(db);
    await service.refundExpenseCash(expenseId:'w05-refund-reverse',expenseTitle:'Refund reverse',requestedAmount:20,
      maxRefundAmount:20,cashLocationId:'w05-refund-drawer',cashDrawerSessionId:'w05-refund-shift',refundKey:'reverse');
    final reversed = await CashReversalService(db).reverseReference(referenceType:'expense_refund',referenceId:'w05-refund-reverse:reverse',
      reason:'undo refund',createdBy:'tester',createdByUserId:'user-1',deviceId:'dev-1',occurredAt:DateTime.utc(2026,9,7,12,2));
    expect(reversed,greaterThan(0)); expect(await _cash(db),0);
    expect(await _count(db,"SELECT COUNT(*) n FROM cash_ledger_transactions WHERE reference_type='expense_refund' AND reference_id='w05-refund-reverse:reverse'"),2);
  });
}
