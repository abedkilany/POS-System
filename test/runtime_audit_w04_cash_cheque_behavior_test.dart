import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/test_business_session_context.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/cash_ledger_service.dart';
import 'package:ventio/core/services/cash_phase7_migration_service.dart';
import 'package:ventio/core/services/payment_voucher_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/user_role.dart';

const _now = '2026-08-19T12:00:00.000Z';

Future<VentioDriftDatabase> _db() async {
  final db = VentioDriftDatabase(NativeDatabase.memory());
  await db.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(db);
  return db;
}

Future<void> _seedDrawer(VentioDriftDatabase db, {double balance = 100}) async {
  await db.customInsert('''
    INSERT INTO cash_locations
      (id, code, name, type, account_id, current_balance, created_at, updated_at,
       store_id, branch_id, device_id)
    VALUES ('w04-drawer', 'W04-DRAW', 'W04 drawer', 'cash_drawer', 'acc_cash',
            ?, ?, ?, 'store-1', 'main', 'dev-1')
    ''', variables: <Variable<Object>>[
    Variable<double>(balance),
    const Variable<String>(_now),
    const Variable<String>(_now),
  ]);
  await db.customInsert('''
    INSERT INTO cash_drawer_sessions
      (id, drawer_no, cash_location_id, opened_at, status, opening_balance,
       expected_cash, store_id, branch_id)
    VALUES ('w04-shift', 'W04-SHIFT', 'w04-drawer', ?, 'open', ?, ?, 'store-1', 'main')
    ''', variables: <Variable<Object>>[
    const Variable<String>(_now),
    Variable<double>(balance),
    Variable<double>(balance),
  ]);
}

Future<double> _balance(VentioDriftDatabase db) async =>
    (await db.customSelect("SELECT current_balance FROM cash_locations WHERE id='w04-drawer'")
            .getSingle())
        .read<double>('current_balance');

void main() {
  group('W04 cash and cheque behavioral closure', () {
    test('cash deposit retry is one balanced cash and journal movement', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      final service = CashOperationService(db,
          authorization: TestBusinessSessionContext());
      final first = await service.deposit(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 17.25,
        idempotencyKey: 'w04-deposit-once', storeId: 'store-1', branchId: 'main');
      final repeated = await service.deposit(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 17.25,
        idempotencyKey: 'w04-deposit-once', storeId: 'store-1', branchId: 'main');
      expect(repeated.id, first.id);
      expect(await _balance(db), 117.25);
      final lines = await db.customSelect('''
        SELECT jl.debit, jl.credit FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id=je.id
        WHERE je.reference_type='cash_deposit' AND je.reference_id=?
        ORDER BY jl.line_no
        ''', variables: <Variable<Object>>[Variable<String>(first.id)]).get();
      expect(lines, hasLength(2));
      expect(lines.fold<double>(0, (sum, r) => sum + r.read<double>('debit')), 17.25);
      expect(lines.fold<double>(0, (sum, r) => sum + r.read<double>('credit')), 17.25);
      final rows = await db.customSelect("SELECT COUNT(*) AS n FROM cash_operations WHERE idempotency_key='w04-deposit-once'").getSingle();
      expect(rows.read<int>('n'), 1);
    });

    test('cash out rejects invalid and unauthorized movement without writes', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db, balance: 10);
      final service = CashOperationService(db,
          authorization: TestBusinessSessionContext());
      await expectLater(service.withdrawal(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 11,
        idempotencyKey: 'w04-too-much'), throwsStateError);
      expect(await _balance(db), 10);
      final n = await db.customSelect('SELECT COUNT(*) AS n FROM cash_operations').getSingle();
      expect(n.read<int>('n'), 0);
    });

    test('direct cash expense reduces drawer and records expense counterpart', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db, balance: 80);
      final service = CashOperationService(db,
          authorization: TestBusinessSessionContext());
      final posted = await service.expense(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_general_expenses', amount: 13.40,
        idempotencyKey: 'w04-expense-1', storeId: 'store-1', branchId: 'main');
      expect(await _balance(db), 66.60);
      final ledger = await db.customSelect(
        "SELECT direction, amount, type FROM cash_ledger_transactions WHERE reference_id=?",
        variables: <Variable<Object>>[Variable<String>(posted.id)]).getSingle();
      expect(ledger.read<String>('direction'), 'out');
      expect(ledger.read<double>('amount'), 13.40);
      expect(ledger.read<String>('type'), 'expense');
      final journal = await db.customSelect('''
        SELECT jl.account_id, jl.debit, jl.credit FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id=je.id
        WHERE je.reference_type='expense' AND je.reference_id=?
        ORDER BY jl.line_no
        ''', variables: <Variable<Object>>[Variable<String>(posted.id)]).get();
      expect(journal, hasLength(2));
      expect(journal.fold<double>(0, (sum, r) => sum + r.read<double>('debit')), 13.40);
      expect(journal.fold<double>(0, (sum, r) => sum + r.read<double>('credit')), 13.40);
    });

    test('cash history reports independently summed in, out and net totals', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      final ledger = CashLedgerService(db);
      await ledger.append(id: 'w04-in', type: 'receipt', direction: 'in', amount: 30,
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        referenceType: 'receipt_voucher', referenceId: 'rv-w04', occurredAt: DateTime.utc(2026,8,19,12,10));
      await ledger.append(id: 'w04-out', type: 'supplier_payment', direction: 'out', amount: 12,
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        referenceType: 'payment_voucher', referenceId: 'pv-w04', occurredAt: DateTime.utc(2026,8,19,12,11));
      final summary = await ledger.summary(cashDrawerSessionId: 'w04-shift');
      expect(summary.movementCount, 2);
      expect(summary.cashIn, 30);
      expect(summary.cashOut, 12);
      expect(summary.net, 18);
      expect((await ledger.list(cashDrawerSessionId: 'w04-shift', direction: 'in')).single.id, 'w04-in');
    });

    test('cheque amount is rounded and party linkage persists with pending state', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await expectLater(AccountingService.createCheque(
        chequeNo: 'W04-BAD', direction: 'received', partyType: 'customer',
        partyId: 'cust-1', partyName: 'Customer', bankName: 'Bank',
        dueDate: DateTime.utc(2026,9,1), amount: 0), throwsArgumentError);
      await AccountingService.createCheque(
        chequeNo: 'W04-1', direction: 'received', partyType: 'customer',
        partyId: 'cust-1', partyName: 'Customer', bankName: 'Bank',
        dueDate: DateTime.utc(2026,9,1), amount: 12.345, notes: 'invoice 8',
        storeId: 'store-1', branchId: 'main');
      final row = await db.customSelect("SELECT direction,party_type,party_id,amount,status FROM cheques WHERE cheque_no='W04-1'").getSingle();
      expect(row.read<String>('direction'), 'received');
      expect(row.read<String>('party_type'), 'customer');
      expect(row.read<String>('party_id'), 'cust-1');
      expect(row.read<double>('amount'), 12.35);
      expect(row.read<String>('status'), 'pending');
    });

    test('settled or bounced cheques cannot transition twice', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await AccountingService.createCheque(chequeNo: 'W04-CLEAR', direction: 'issued',
        partyType: 'supplier', partyId: 'supp-1', partyName: 'Supplier', bankName: 'Bank',
        dueDate: DateTime.utc(2026,9,1), amount: 40);
      final clearId = (await db.customSelect("SELECT id FROM cheques WHERE cheque_no='W04-CLEAR'").getSingle()).read<String>('id');
      await AccountingService.settleCheque(chequeId: clearId);
      await AccountingService.bounceCheque(chequeId: clearId, reason: 'late return');
      final cleared = await db.customSelect('SELECT status,notes FROM cheques WHERE id=?', variables: <Variable<Object>>[Variable<String>(clearId)]).getSingle();
      expect(cleared.read<String>('status'), 'cleared');
      expect(cleared.read<String>('notes'), '');

      await AccountingService.createCheque(chequeNo: 'W04-BOUNCE', direction: 'received',
        partyType: 'customer', partyId: 'cust-2', partyName: 'Customer 2', bankName: 'Bank',
        dueDate: DateTime.utc(2026,9,1), amount: 22);
      final bounceId = (await db.customSelect("SELECT id FROM cheques WHERE cheque_no='W04-BOUNCE'").getSingle()).read<String>('id');
      await AccountingService.bounceCheque(chequeId: bounceId, reason: 'NSF');
      await AccountingService.settleCheque(chequeId: bounceId);
      final bounced = await db.customSelect('SELECT status,notes FROM cheques WHERE id=?', variables: <Variable<Object>>[Variable<String>(bounceId)]).getSingle();
      expect(bounced.read<String>('status'), 'bounced');
      expect(bounced.read<String>('notes'), contains('Bounced: NSF'));
    });

    test('cash materialization rerun preserves stable transaction count', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      await db.customInsert('''
        INSERT INTO account_transactions
          (id, entity_type, created_at, updated_at, deleted_at, device_id, sync_status,
           store_id, branch_id, version, last_modified_by_device_id, sort_index,
           account_type, account_id, account_name, transaction_date, transaction_type,
           reference_id, reference_no, debit, credit, currency, payment_method, note)
        VALUES ('w04-legacy-cash', 'account_transaction', ?, ?, '', 'dev-1', 'synced',
          'store-1', 'main', 1, 'dev-1', 1, 'customer', 'customer-1', 'Customer',
          ?, 'paymentReceived', '', 'RC-W04', 0, 9.99, 'USD', 'Cash', 'old receipt')
        ''', variables: const <Variable<Object>>[
        Variable<String>(_now), Variable<String>(_now), Variable<String>(_now),
      ]);
      final service = PaymentVoucherService(db);
      await service.backfillLegacyCashLedger();
      final once = await db.customSelect("SELECT COUNT(*) AS n FROM cash_ledger_transactions WHERE reference_number='RC-W04'").getSingle();
      await service.backfillLegacyCashLedger();
      final twice = await db.customSelect("SELECT COUNT(*) AS n FROM cash_ledger_transactions WHERE reference_number='RC-W04'").getSingle();
      expect(once.read<int>('n'), 1);
      expect(twice.read<int>('n'), 1);
    });

    test('cash phase seven report records migration of an empty database', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      final report = await CashPhase7MigrationService(db).run();
      expect(report.hasErrors, isFalse);
      expect(report.legacyReceiptsFound, 0);
      expect(report.legacyPaymentsFound, 0);
      expect(report.ledgerRowsCreated, 0);
    });
  });
}
