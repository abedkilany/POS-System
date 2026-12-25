import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'support/test_business_session_context.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/cash_ledger_service.dart';
import 'package:ventio/core/services/cash_phase7_migration_service.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
import 'package:ventio/core/services/cash_receipt_pdf_service.dart';
import 'package:ventio/core/services/cash_shift_report_pdf_service.dart';
import 'package:ventio/models/cash_ledger_transaction.dart';
import 'package:ventio/models/store_profile.dart';
import 'phase5_manufacturing_transfer_test.dart' as phase5Support;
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
  TestWidgetsFlutterBinding.ensureInitialized();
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

    test('cash movement requires manage permission before persisting', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      final denied = CashOperationService(db,
        authorization: TestBusinessSessionContext(permissions: <String>{}));
      await expectLater(denied.deposit(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 7,
        idempotencyKey: 'w04-denied'), throwsStateError);
      await expectLater(denied.withdrawal(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 7,
        idempotencyKey: 'w04-denied-withdrawal'), throwsStateError);
      await expectLater(denied.expense(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_general_expenses', amount: 7,
        idempotencyKey: 'w04-denied-expense'), throwsStateError);
      final allowed = CashOperationService(db,
        authorization: TestBusinessSessionContext());
      await expectLater(allowed.deposit(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 0,
        idempotencyKey: 'w04-invalid-zero'), throwsArgumentError);
      await expectLater(allowed.expense(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_general_expenses', amount: 101,
        idempotencyKey: 'w04-expense-unfunded'), throwsStateError);
      expect(await _balance(db), 100);
      final count = await db.customSelect('SELECT COUNT(*) AS n FROM cash_operations').getSingle();
      expect(count.read<int>('n'), 0);
    });

    test('concurrent cash deposit retries create one deposit', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      final service = CashOperationService(db,
        authorization: TestBusinessSessionContext());
      final results = await Future.wait(<Future<CashOperationResult>>[
        service.deposit(cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
          counterpartAccountId: 'acc_owner_capital', amount: 9, idempotencyKey: 'w04-deposit-race'),
        service.deposit(cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
          counterpartAccountId: 'acc_owner_capital', amount: 9, idempotencyKey: 'w04-deposit-race'),
      ]);
      expect(results.first.id, results.last.id);
      expect(await _balance(db), 109);
      final count = await db.customSelect("SELECT COUNT(*) AS n FROM cash_operations WHERE idempotency_key='w04-deposit-race'").getSingle();
      expect(count.read<int>('n'), 1);
    });

    test('cash withdrawal replay with the same key removes cash once', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      final service = CashOperationService(db,
        authorization: TestBusinessSessionContext());
      final one = await service.withdrawal(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 8,
        idempotencyKey: 'w04-withdraw-once');
      final two = await service.withdrawal(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 8,
        idempotencyKey: 'w04-withdraw-once');
      expect(two.id, one.id);
      expect(await _balance(db), 92);
      final count = await db.customSelect("SELECT COUNT(*) AS n FROM cash_operations WHERE idempotency_key='w04-withdraw-once'").getSingle();
      expect(count.read<int>('n'), 1);
    });

    test('direct cash expense retry is one expense and one balance change', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db, balance: 80);
      final service = CashOperationService(db,
        authorization: TestBusinessSessionContext());
      final operations = await Future.wait(<Future<CashOperationResult>>[
        service.expense(cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
          counterpartAccountId: 'acc_general_expenses', amount: 5,
          idempotencyKey: 'w04-expense-once'),
        service.expense(cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
          counterpartAccountId: 'acc_general_expenses', amount: 5,
          idempotencyKey: 'w04-expense-once'),
      ]);
      final first = operations.first;
      final repeated = operations.last;
      expect(repeated.id, first.id);
      expect(await _balance(db), 75);
      final count = await db.customSelect("SELECT COUNT(*) AS n FROM cash_operations WHERE idempotency_key='w04-expense-once'").getSingle();
      expect(count.read<int>('n'), 1);
    });

    test('concurrent opening balance retries keep one journal reference', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await AccountingService.createCashLocation(
        name: 'W04 opening race', type: 'cash_drawer', code: 'w04-opening-race', accountId: 'acc_cash');
      final locationId = (await db.customSelect(
        "SELECT id FROM cash_locations WHERE code='W04-OPENING-RACE'").getSingle()).read<String>('id');
      Future<bool> postOpening() async {
        try {
          await AccountingService.recordOpeningCashLocationBalance(
            cashLocationId: locationId, amount: 18.50);
          return true;
        } on StateError {
          return false;
        }
      }
      await Future.wait(<Future<bool>>[postOpening(), postOpening()]);
      final rows = await db.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type='opening_balance' AND reference_id=?",
        variables: <Variable<Object>>[Variable<String>('opening-balance-$locationId')]).getSingle();
      final location = await db.customSelect('SELECT current_balance FROM cash_locations WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(locationId)]).getSingle();
      expect(rows.read<int>('n'), 1);
      expect(location.read<double>('current_balance'), 18.50);
    });

    test('cash transfer atomically moves value once across two cash locations', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      for (final row in <List<Object>>[
        <Object>['w04-from', 'W04-FROM', 100.0],
        <Object>['w04-to', 'W04-TO', 20.0],
      ]) {
        await db.customInsert('''
          INSERT INTO cash_locations
            (id,code,name,type,account_id,current_balance,created_at,updated_at,store_id,branch_id)
          VALUES (?,?,?,'cash_drawer','acc_cash',?,?,?,'store-1','main')
          ''', variables: <Variable<Object>>[
          Variable<String>(row[0] as String),
          Variable<String>(row[1] as String),
          Variable<String>('location ${row[1]}'),
          Variable<double>(row[2] as double),
          const Variable<String>(_now),
          const Variable<String>(_now),
        ]);
      }
      final auth = TestBusinessSessionContext();
      final outcomes = await Future.wait(<Future<String>>[
        AccountingService.createCashTransfer(
          authorization: auth, fromLocationId: 'w04-from', toLocationId: 'w04-to',
          amount: 30, transferKind: 'vault_transfer', idempotencyKey: 'w04-transfer-once',
          storeId: 'store-1', branchId: 'main', notifyChange: false),
        AccountingService.createCashTransfer(
          authorization: auth, fromLocationId: 'w04-from', toLocationId: 'w04-to',
          amount: 30, transferKind: 'vault_transfer', idempotencyKey: 'w04-transfer-once',
          storeId: 'store-1', branchId: 'main', notifyChange: false),
      ]);
      final one = outcomes.first;
      final two = outcomes.last;
      expect(two, one);
      final from = (await db.customSelect("SELECT current_balance FROM cash_locations WHERE id='w04-from'").getSingle()).read<double>('current_balance');
      final to = (await db.customSelect("SELECT current_balance FROM cash_locations WHERE id='w04-to'").getSingle()).read<double>('current_balance');
      expect(from, 70);
      expect(to, 50);
      final legs = await db.customSelect(
        "SELECT direction,amount FROM cash_ledger_transactions WHERE reference_type='cash_transfer' AND reference_id=?",
        variables: <Variable<Object>>[Variable<String>(one)]).get();
      expect(legs, hasLength(2));
      expect(legs.map((r) => r.read<String>('direction')).toSet(), <String>{'in','out'});
      expect(legs.every((r) => r.read<double>('amount') == 30), isTrue);
    });

    test('shift report PDF summary and detail outputs follow requested mode', () async {
      final session = CashShiftReportSession(
        id: 'w04-pdf-shift', drawerNo: 'W04-PDF', cashLocationId: 'w04-drawer',
        cashLocationName: 'W04 PDF drawer', openedAt: DateTime.utc(2026, 8, 19, 12),
        closedAt: DateTime.utc(2026, 8, 19, 13), openingBalance: 50,
        expectedCash: 58, countedCash: 58, difference: 0, notes: '',
        openedBy: 'Cashier', closedBy: 'Manager', branchId: 'main');
      final movements = <CashLedgerTransaction>[
        CashLedgerTransaction(id: 'w04-pdf-in', type: 'receipt', direction: 'in',
          amount: 12, cashLocationId: 'w04-drawer', referenceNumber: 'RC-PDF',
          partyName: 'Customer', createdBy: 'Cashier',
          occurredAt: DateTime.utc(2026, 8, 19, 12, 30)),
        CashLedgerTransaction(id: 'w04-pdf-out', type: 'expense', direction: 'out',
          amount: 4, cashLocationId: 'w04-drawer', referenceNumber: 'EX-PDF',
          partyName: 'Office', createdBy: 'Cashier',
          occurredAt: DateTime.utc(2026, 8, 19, 12, 40)),
      ];
      final summary = await CashShiftReportPdfService.buildShiftPdf(
        session: session, movements: movements, detailed: false,
        profile: StoreProfile.defaults);
      final detail = await CashShiftReportPdfService.buildShiftPdf(
        session: session, movements: movements, detailed: true,
        profile: StoreProfile.defaults);
      expect(summary.take(4).toList(), <int>[37, 80, 68, 70]);
      expect(detail.take(4).toList(), <int>[37, 80, 68, 70]);
      expect(detail.length, greaterThan(summary.length));
      final emptyDetail = await CashShiftReportPdfService.buildShiftPdf(
        session: session, movements: const <CashLedgerTransaction>[], detailed: true,
        profile: StoreProfile.defaults);
      final emptySummary = await CashShiftReportPdfService.buildShiftPdf(
        session: session, movements: const <CashLedgerTransaction>[], detailed: false,
        profile: StoreProfile.defaults);
      expect(emptyDetail.take(4).toList(), <int>[37, 80, 68, 70]);
      expect(emptyDetail.length, greaterThan(1000));
      expect(emptySummary.take(4).toList(), <int>[37, 80, 68, 70]);
      expect(emptySummary.length, greaterThan(1000));
    });

    test('cash receipt PDF is produced for the selected ledger transaction', () async {
      final transaction = CashLedgerTransaction(
        id: 'w04-pdf-receipt', type: 'receipt', direction: 'in', amount: 27.50,
        cashLocationId: 'w04-drawer', referenceType: 'receipt_voucher',
        referenceId: 'rv-w04-pdf', referenceNumber: 'RC-W04-PDF',
        partyType: 'customer', partyId: 'customer-pdf', partyName: 'PDF customer',
        occurredAt: DateTime.utc(2026, 8, 19, 12, 45));
      final bytes = await CashReceiptPdfService.buildReceiptPdf(
        transaction: transaction, profile: StoreProfile.defaults);
      expect(bytes.take(4).toList(), <int>[37, 80, 68, 70]);
      expect(bytes.length, greaterThan(500));
      final sparse = await CashReceiptPdfService.buildReceiptPdf(
        transaction: CashLedgerTransaction(id: 'w04-empty-receipt', type: '',
          direction: '', amount: 0, cashLocationId: ''),
        profile: StoreProfile.defaults);
      expect(sparse.take(4).toList(), <int>[37, 80, 68, 70]);
    });

    test('closed shift report returns persisted count, variance and drawer identity', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await AccountingService.createCashLocation(
        name: 'W04 report drawer', type: 'cash_drawer', code: 'w04-report-drawer', accountId: 'acc_cash');
      final locationId = (await db.customSelect(
        "SELECT id FROM cash_locations WHERE code='W04-REPORT-DRAWER'").getSingle()).read<String>('id');
      final auth = TestBusinessSessionContext();
      await AccountingService.openCashDrawer(authorization: auth,
        drawerNo: 'W04-REPORT', openingBalance: 60, cashLocationId: locationId);
      final sessionId = (await db.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id=? AND status='open'",
        variables: <Variable<Object>>[Variable<String>(locationId)]).getSingle()).read<String>('id');
      await AccountingService.closeCashDrawer(
        authorization: auth, sessionId: sessionId, countedCash: 57);
      final report = await AccountingService.listClosedCashDrawerSessions(limit: 0);
      final session = report.singleWhere((item) => item.id == sessionId);
      expect(session.drawerNo, 'W04-REPORT');
      expect(session.cashLocationName, 'W04 report drawer');
      expect(session.openingBalance, 60);
      expect(session.expectedCash, 60);
      expect(session.countedCash, 57);
      expect(session.difference, -3);
    });

    test('cash transfer balances and ledger survive SQLite reopen', () async {
      final directory = await Directory.systemTemp.createTemp('w04-transfer-restart-');
      final file = File('${directory.path}/cash.sqlite');
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      for (final row in <List<Object>>[
        <Object>['w04-from-restart', 'W04-FROM-RESTART', 100.0],
        <Object>['w04-to-restart', 'W04-TO-RESTART', 20.0],
      ]) {
        await db.customInsert('''
          INSERT INTO cash_locations
            (id,code,name,type,account_id,current_balance,created_at,updated_at,store_id,branch_id)
          VALUES (?,?,?,'cash_drawer','acc_cash',?,?,?,'store-1','main')
          ''', variables: <Variable<Object>>[
          Variable<String>(row[0] as String), Variable<String>(row[1] as String),
          Variable<String>('location ${row[1]}'), Variable<double>(row[2] as double),
          const Variable<String>(_now), const Variable<String>(_now),
        ]);
      }
      final transferId = await AccountingService.createCashTransfer(
        authorization: TestBusinessSessionContext(),
        fromLocationId: 'w04-from-restart', toLocationId: 'w04-to-restart',
        amount: 14, idempotencyKey: 'w04-restart-transfer', notifyChange: false);
      await db.close();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
        await directory.delete(recursive: true);
      });
      final from = (await db.customSelect("SELECT current_balance FROM cash_locations WHERE id='w04-from-restart'").getSingle()).read<double>('current_balance');
      final to = (await db.customSelect("SELECT current_balance FROM cash_locations WHERE id='w04-to-restart'").getSingle()).read<double>('current_balance');
      final transfer = await db.customSelect('SELECT id,amount,status FROM cash_transfers WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(transferId)]).getSingle();
      expect(from, 86);
      expect(to, 34);
      expect(transfer.read<double>('amount'), 14);
      expect(transfer.read<String>('status'), 'posted');
      final legs = await db.customSelect(
        'SELECT COUNT(*) AS n FROM cash_ledger_transactions WHERE reference_id=?',
        variables: <Variable<Object>>[Variable<String>(transferId)]).getSingle();
      expect(legs.read<int>('n'), 2);
    });

    test('cash transfer rejects an unauthorised and unfunded request without partial writes', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      for (final row in <List<Object>>[
        <Object>['w04-from', 'W04-FROM', 10.0],
        <Object>['w04-to', 'W04-TO', 20.0],
      ]) {
        await db.customInsert('''
          INSERT INTO cash_locations
            (id,code,name,type,account_id,current_balance,created_at,updated_at,store_id,branch_id)
          VALUES (?,?,?,'cash_drawer','acc_cash',?,?,?,'store-1','main')
          ''', variables: <Variable<Object>>[
          Variable<String>(row[0] as String), Variable<String>(row[1] as String),
          Variable<String>('location ${row[1]}'), Variable<double>(row[2] as double),
          const Variable<String>(_now), const Variable<String>(_now),
        ]);
      }
      await expectLater(AccountingService.createCashTransfer(
        authorization: TestBusinessSessionContext(permissions: <String>{}),
        fromLocationId: 'w04-from', toLocationId: 'w04-to', amount: 5,
        idempotencyKey: 'w04-transfer-denied', notifyChange: false), throwsStateError);
      await expectLater(AccountingService.createCashTransfer(
        authorization: TestBusinessSessionContext(),
        fromLocationId: 'w04-from', toLocationId: 'w04-to', amount: 11,
        idempotencyKey: 'w04-transfer-unfunded', notifyChange: false), throwsStateError);
      final from = (await db.customSelect("SELECT current_balance FROM cash_locations WHERE id='w04-from'").getSingle()).read<double>('current_balance');
      final to = (await db.customSelect("SELECT current_balance FROM cash_locations WHERE id='w04-to'").getSingle()).read<double>('current_balance');
      expect(from, 10);
      expect(to, 20);
      final count = await db.customSelect('SELECT COUNT(*) AS n FROM cash_transfers').getSingle();
      expect(count.read<int>('n'), 0);
    });

    test('cash history clamps zero page size and returns one matching movement', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      final ledger = CashLedgerService(db);
      await ledger.append(id: 'w04-history-one', type: 'receipt', direction: 'in', amount: 4,
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        referenceType: 'receipt_voucher', referenceId: 'rv-w04-history',
        occurredAt: DateTime.utc(2026, 8, 19, 12, 5));
      final page = await ledger.list(cashLocationId: 'w04-drawer', limit: 0);
      expect(page, hasLength(1));
      expect(page.single.id, 'w04-history-one');
      expect(await ledger.count(cashLocationId: 'w04-drawer'), 1);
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

    test('drawer opening funding posts linked cash transfer from vault', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await AccountingService.createCashLocation(
        name: 'W04 funded drawer', type: 'cash_drawer', code: 'w04-funded-drawer');
      await AccountingService.createCashLocation(
        name: 'W04 funding vault', type: 'main_vault', code: 'w04-funding-vault');
      final drawer = (await db.customSelect("SELECT id FROM cash_locations WHERE code='W04-FUNDED-DRAWER'").getSingle()).read<String>('id');
      final vault = (await db.customSelect("SELECT id FROM cash_locations WHERE code='W04-FUNDING-VAULT'").getSingle()).read<String>('id');
      await db.customUpdate('UPDATE cash_locations SET current_balance=200 WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(vault)]);
      await AccountingService.openCashDrawer(
        authorization: TestBusinessSessionContext(), drawerNo: 'W04-FUNDED',
        openingBalance: 75, cashLocationId: drawer, fundingLocationId: vault,
        storeId: 'store-1', branchId: 'main');
      final balances = await db.customSelect(
        'SELECT id,account_id,current_balance FROM cash_locations WHERE id IN (?,?)',
        variables: <Variable<Object>>[Variable<String>(drawer),Variable<String>(vault)]).get();
      final byId = <String,double>{for (final row in balances) row.read<String>('id'): row.read<double>('current_balance')};
      expect(byId[drawer], 75);
      expect(byId[vault], 125);
      final transfer = await db.customSelect(
        "SELECT id,amount FROM cash_transfers WHERE from_location_id=? AND to_location_id=?",
        variables: <Variable<Object>>[Variable<String>(vault),Variable<String>(drawer)]).getSingle();
      expect(transfer.read<double>('amount'), 75);
      final session = await db.customSelect(
        "SELECT id,opening_balance,status FROM cash_drawer_sessions WHERE cash_location_id=? AND status='open'",
        variables: <Variable<Object>>[Variable<String>(drawer)]).getSingle();
      expect(session.read<double>('opening_balance'), 75);
      final transferId = transfer.read<String>('id');
      final locationsById = {for (final row in balances) row.read<String>('id'): row};
      final drawerAccount = locationsById[drawer]!.read<String>('account_id');
      final vaultAccount = locationsById[vault]!.read<String>('account_id');
      expect(drawerAccount, isNot(vaultAccount));
      final journal = await db.customSelect(
        "SELECT line.account_id, line.debit, line.credit FROM journal_lines line "
        "JOIN journal_entries entry ON entry.id = line.entry_id "
        "WHERE entry.reference_type = 'cash_transfer' AND entry.reference_id = ? "
        "AND entry.status = 'posted'",
        variables: <Variable<Object>>[Variable<String>(transferId)],
      ).get();
      expect(
        journal.map((row) => (
          row.read<String>('account_id'),
          row.read<double>('debit'),
          row.read<double>('credit'),
        )),
        unorderedEquals(<(String, double, double)>[
          (drawerAccount, 75, 0),
          (vaultAccount, 0, 75),
        ]),
      );
      final legs = await db.customSelect(
        "SELECT cash_location_id, direction, amount FROM cash_ledger_transactions "
        "WHERE reference_type = 'cash_transfer' AND reference_id = ?",
        variables: <Variable<Object>>[Variable<String>(transferId)],
      ).get();
      expect(
        legs.map((row) => (
          row.read<String>('cash_location_id'),
          row.read<String>('direction'),
          row.read<double>('amount'),
        )),
        unorderedEquals(<(String, String, double)>[
          (vault, 'out', 75),
          (drawer, 'in', 75),
        ]),
      );
    });

    test('concurrent drawer open and close requests each commit one shift transition', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await AccountingService.createCashLocation(
        name: 'W04 concurrent drawer', type: 'cash_drawer', code: 'w04-race-drawer',
        accountId: 'acc_cash', storeId: 'store-1', branchId: 'main');
      final locationId = (await db.customSelect(
        "SELECT id FROM cash_locations WHERE code='W04-RACE-DRAWER'").getSingle()).read<String>('id');
      final auth = TestBusinessSessionContext();
      Future<bool> openOnce() async {
        try {
          await AccountingService.openCashDrawer(authorization: auth,
            drawerNo: 'W04-RACE', openingBalance: 40, cashLocationId: locationId);
          return true;
        } on StateError {
          return false;
        }
      }
      final opens = await Future.wait(<Future<bool>>[openOnce(), openOnce()]);
      expect(opens.where((opened) => opened).length, 1);
      final sessionId = (await db.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id=? AND status='open'",
        variables: <Variable<Object>>[Variable<String>(locationId)]).getSingle()).read<String>('id');
      Future<bool> closeOnce() async {
        try {
          await AccountingService.closeCashDrawer(authorization: auth,
            sessionId: sessionId, countedCash: 40);
          return true;
        } on StateError {
          return false;
        }
      }
      final closes = await Future.wait(<Future<bool>>[closeOnce(), closeOnce()]);
      expect(closes.where((closed) => closed).length, 1);
      final rows = await db.customSelect(
        "SELECT status FROM cash_drawer_sessions WHERE cash_location_id=?",
        variables: <Variable<Object>>[Variable<String>(locationId)]).get();
      expect(rows, hasLength(1));
      expect(rows.single.read<String>('status'), 'closed');
    });

    test('drawer open replay and negative close preserve one open session', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await AccountingService.createCashLocation(
        name: 'W04 guard drawer', type: 'cash_drawer', code: 'w04-guard-drawer',
        accountId: 'acc_cash', storeId: 'store-1', branchId: 'main');
      final locationId = (await db.customSelect(
        "SELECT id FROM cash_locations WHERE code='W04-GUARD-DRAWER'").getSingle()).read<String>('id');
      final auth = TestBusinessSessionContext();
      await expectLater(AccountingService.openCashDrawer(
        authorization: TestBusinessSessionContext(permissions: <String>{}),
        drawerNo: 'W04-GUARD', openingBalance: 50, cashLocationId: locationId), throwsStateError);
      await AccountingService.openCashDrawer(
        authorization: auth, drawerNo: 'W04-GUARD', openingBalance: 50,
        cashLocationId: locationId);
      await expectLater(AccountingService.openCashDrawer(
        authorization: auth, drawerNo: 'W04-GUARD', openingBalance: 50,
        cashLocationId: locationId), throwsStateError);
      final sessionId = (await db.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id=? AND status='open'",
        variables: <Variable<Object>>[Variable<String>(locationId)]).getSingle()).read<String>('id');
      await expectLater(AccountingService.closeCashDrawer(
        authorization: TestBusinessSessionContext(permissions: <String>{}),
        sessionId: sessionId, countedCash: 50), throwsStateError);
      await expectLater(AccountingService.closeCashDrawer(
        authorization: auth, sessionId: sessionId, countedCash: -0.01), throwsArgumentError);
      final open = await db.customSelect(
        'SELECT status,counted_cash FROM cash_drawer_sessions WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(sessionId)]).getSingle();
      expect(open.read<String>('status'), 'open');
      expect(open.data['counted_cash'], isNull);
      final count = await db.customSelect(
        "SELECT COUNT(*) AS n FROM cash_drawer_sessions WHERE cash_location_id=? AND status='open'",
        variables: <Variable<Object>>[Variable<String>(locationId)]).getSingle();
      expect(count.read<int>('n'), 1);
    });

    test('cash/accounting mutations appear in the exported sync snapshot', () async {
      final store = await phase5Support.readyPhase5SqliteStore();
      addTearDown(phase5Support.shutdownPhase5SqliteStoreForTesting);
      final db = SqliteMigrationManager.database!;
      final identity = store.runtime.identity;
      await AccountingService.createCashLocation(
        name: 'W04 snapshot drawer', type: 'cash_drawer', code: 'W04-SNAPSHOT-DRAWER',
        accountId: 'acc_cash', isDefault: true, storeId: identity.storeId, branchId: identity.branchId,
        deviceId: store.sync.deviceId);
      await AccountingService.createCashLocation(
        name: 'W04 snapshot vault', type: 'main_vault', code: 'W04-SNAPSHOT-VAULT',
        accountId: 'acc_cash', storeId: identity.storeId, branchId: identity.branchId,
        deviceId: store.sync.deviceId);
      final drawerId = (await db.customSelect(
        "SELECT id FROM cash_locations WHERE code='W04-SNAPSHOT-DRAWER'").getSingle()).read<String>('id');
      final vaultId = (await db.customSelect(
        "SELECT id FROM cash_locations WHERE code='W04-SNAPSHOT-VAULT'").getSingle()).read<String>('id');
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: vaultId, amount: 50, storeId: identity.storeId, branchId: identity.branchId);
      await AccountingService.createPaymentAccount(
        name: 'W04 snapshot card', type: 'card', accountId: 'acc_cash',
        storeId: identity.storeId, branchId: identity.branchId);
      await AccountingService.openCashDrawer(
        authorization: store, drawerNo: 'W04-SNAPSHOT', openingBalance: 40,
        cashLocationId: drawerId, storeId: identity.storeId, branchId: identity.branchId,
        deviceId: store.sync.deviceId);
      final shiftId = (await db.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id=? AND status='open'",
        variables: <Variable<Object>>[Variable<String>(drawerId)]).getSingle()).read<String>('id');
      final service = CashOperationService(db, authorization: TestBusinessSessionContext());
      final deposit = await service.deposit(cashLocationId: drawerId,
        cashDrawerSessionId: shiftId, counterpartAccountId: 'acc_owner_capital', amount: 15,
        idempotencyKey: 'w04-sync-deposit', storeId: identity.storeId, branchId: identity.branchId);
      final withdrawal = await service.withdrawal(cashLocationId: drawerId,
        cashDrawerSessionId: shiftId, counterpartAccountId: 'acc_owner_capital', amount: 5,
        idempotencyKey: 'w04-sync-withdrawal', storeId: identity.storeId, branchId: identity.branchId);
      final expense = await service.expense(cashLocationId: drawerId,
        cashDrawerSessionId: shiftId, counterpartAccountId: 'acc_general_expenses', amount: 2,
        idempotencyKey: 'w04-sync-expense', storeId: identity.storeId, branchId: identity.branchId);
      final transferId = await AccountingService.createCashTransfer(
        authorization: TestBusinessSessionContext(), fromLocationId: drawerId,
        toLocationId: vaultId, amount: 10, fromSessionId: shiftId,
        idempotencyKey: 'w04-sync-transfer', storeId: identity.storeId,
        branchId: identity.branchId, deviceId: store.sync.deviceId);
      await CashReversalService(db).reverseReference(
        referenceType: 'cash_deposit', referenceId: deposit.id, reason: 'sync reversal');
      await AccountingService.closeCashDrawer(
        authorization: store, sessionId: shiftId, countedCash: 23,
        closedBy: 'W04 snapshot tester');
      await db.customInsert('''
        INSERT INTO account_transactions
          (id,entity_type,created_at,updated_at,deleted_at,device_id,sync_status,store_id,branch_id,
           version,last_modified_by_device_id,sort_index,account_type,account_id,account_name,
           transaction_date,transaction_type,reference_id,reference_no,debit,credit,currency,payment_method,note)
        VALUES ('w04-snapshot-legacy','account_transaction',?,?,'','dev-w04','synced',?,?,1,
          'dev-w04',1,'customer','w04-sync-customer','Sync Customer',?,'paymentReceived','',
          'RC-W04-SNAPSHOT',0,4,'USD','Cash','snapshot migration receipt')
        ''', variables: <Variable<Object>>[
        Variable<String>(_now), Variable<String>(_now), Variable<String>(identity.storeId),
        Variable<String>(identity.branchId), Variable<String>(_now),
      ]);
      await CashPhase7MigrationService(db).run();
      final chunks = await store.sync.exportSnapshotChunks(kind: 'full_store');
      final payload = store.sync.snapshotPayloadFromChunks(chunks);
      List<Map<String, dynamic>> collection(String key) =>
          (payload[key] as List<dynamic>).cast<Map<String, dynamic>>();
      expect(collection('cashLocations').any((row) => row['id'] == drawerId), isTrue);
      expect(collection('cashLocations').any((row) => row['id'] == vaultId), isTrue);
      final snapshotShift = collection('cashDrawerSessions').singleWhere((row) => row['id'] == shiftId);
      expect(snapshotShift['status'], 'closed');
      expect(snapshotShift['counted_cash'], 23);
      expect(collection('paymentAccounts').any((row) => row['name'] == 'W04 snapshot card'), isTrue);
      expect(collection('receiptVouchers').any((row) => row['id'] == 'legacy_receipt_w04-snapshot-legacy'), isTrue);
      expect(collection('cashOperations').any((row) => row['id'] == deposit.id), isTrue);
      expect(collection('cashOperations').any((row) => row['id'] == withdrawal.id), isTrue);
      expect(collection('cashOperations').any((row) => row['id'] == expense.id), isTrue);
      expect(collection('cashTransfers').any((row) => row['id'] == transferId), isTrue);
      expect(collection('cashLedgerTransactions').any((row) => row['reference_id'] == deposit.id && row['reversal_of_id'] != ''), isTrue);
      expect(collection('journalEntries').any((row) => row['reference_id'] == deposit.id), isTrue);
    });

    test('cash location creation with an invalid account leaves no partial row', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await expectLater(AccountingService.createCashLocation(
        name: 'W04 bad linked drawer', type: 'cash_drawer', code: 'W04-BAD-LINK',
        accountId: 'missing-account'), throwsStateError);
      final rows = await db.customSelect(
        "SELECT COUNT(*) AS n FROM cash_locations WHERE code='W04-BAD-LINK'").getSingle();
      expect(rows.read<int>('n'), 0);
    });

    test('concurrent cash location retries with one code leave one location', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      Future<void> create() => AccountingService.createCashLocation(
        name: 'W04 retry drawer', type: 'cash_drawer', code: 'W04-RETRY-DRAWER',
        accountId: 'acc_cash');
      await Future.wait(<Future<void>>[create(), create()]);
      final count = await db.customSelect(
        "SELECT COUNT(*) AS n FROM cash_locations WHERE code='W04-RETRY-DRAWER' AND deleted_at='' ").getSingle();
      expect(count.read<int>('n'), 1);
    });

    test('cash location and opening metadata survive SQLite restart', () async {
      final directory = await Directory.systemTemp.createTemp('w04-location-restart-');
      final file = File('${directory.path}/cash.sqlite');
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      await AccountingService.createCashLocation(
        name: 'W04 durable drawer', type: 'cash_drawer', code: 'W04-DURABLE', accountId: 'acc_cash');
      final locationId = (await db.customSelect(
        "SELECT id FROM cash_locations WHERE code='W04-DURABLE'").getSingle()).read<String>('id');
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: locationId, amount: 90);
      await AccountingService.createPaymentAccount(
        name: 'W04 durable card', type: 'card', accountId: 'acc_cash');
      await db.close();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
        await directory.delete(recursive: true);
      });
      final location = await db.customSelect(
        'SELECT name,current_balance FROM cash_locations WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(locationId)]).getSingle();
      final payment = await db.customSelect(
        "SELECT account_id FROM payment_accounts WHERE name='W04 durable card'").getSingle();
      final journal = await db.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type='opening_balance' AND reference_id=?",
        variables: <Variable<Object>>[Variable<String>('opening-balance-$locationId')]).getSingle();
      expect(location.read<String>('name'), 'W04 durable drawer');
      expect(location.read<double>('current_balance'), 90);
      expect(payment.read<String>('account_id'), 'acc_cash');
      expect(journal.read<int>('n'), 1);
    });

    test('cash location opening amount and payment account persist with linked accounts', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await expectLater(AccountingService.createCashLocation(
        name: '   ', type: 'cash_drawer', accountId: 'acc_cash'), throwsArgumentError);
      await AccountingService.createCashLocation(
        name: 'W04 front', type: 'cash_drawer', code: 'w04-front',
        accountId: 'acc_cash', isDefault: true, storeId: 'store-1', branchId: 'main');
      final location = await db.customSelect(
        "SELECT id,current_balance,is_default,account_id FROM cash_locations WHERE code='W04-FRONT'").getSingle();
      final locationId = location.read<String>('id');
      expect(location.read<double>('current_balance'), 0);
      expect(location.read<int>('is_default'), 1);
      expect(location.read<String>('account_id'), 'acc_cash');
      await expectLater(AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: locationId, amount: 0), throwsArgumentError);
      final beforeOpening = await db.customSelect(
        'SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type=\'opening_balance\' AND reference_id=?',
        variables: <Variable<Object>>[Variable<String>('opening-balance-$locationId')]).getSingle();
      expect(beforeOpening.read<int>('n'), 0);
      await AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: locationId, amount: 25.35,
        storeId: 'store-1', branchId: 'main', notes: 'counted opening cash');
      await expectLater(AccountingService.recordOpeningCashLocationBalance(
        cashLocationId: locationId, amount: 25.35), throwsStateError);
      expect((await db.customSelect('SELECT current_balance FROM cash_locations WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(locationId)]).getSingle()).read<double>('current_balance'), 25.35);
      final journal = await db.customSelect("""
        SELECT jl.debit,jl.credit FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id=je.id
        WHERE je.reference_type='opening_balance' AND je.reference_id=?
        ORDER BY jl.line_no
        """, variables: <Variable<Object>>[Variable<String>('opening-balance-$locationId')]).get();
      expect(journal, hasLength(2));
      expect(journal.fold<double>(0, (s,r) => s+r.read<double>('debit')), 25.35);
      expect(journal.fold<double>(0, (s,r) => s+r.read<double>('credit')), 25.35);
      await expectLater(AccountingService.createPaymentAccount(
        name: 'W04 bad payment account', type: 'cash', accountId: 'missing-account'), throwsStateError);
      final absent = await db.customSelect(
        "SELECT COUNT(*) AS n FROM payment_accounts WHERE name='W04 bad payment account'").getSingle();
      expect(absent.read<int>('n'), 0);
      await AccountingService.createPaymentAccount(
        name: 'W04 cash account', type: 'cash', accountId: 'acc_cash', isDefault: true,
        storeId: 'store-1', branchId: 'main');
      final payment = await db.customSelect("SELECT account_id,is_default FROM payment_accounts WHERE name='W04 cash account'").getSingle();
      expect(payment.read<String>('account_id'), 'acc_cash');
      expect(payment.read<int>('is_default'), 1);
    });

    test('drawer opening and close reconcile counted cash against recorded movements', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await AccountingService.createCashLocation(
        name: 'W04 shift drawer', type: 'cash_drawer', code: 'w04-shift-drawer',
        accountId: 'acc_cash', storeId: 'store-1', branchId: 'main');
      final location = await db.customSelect(
        "SELECT id FROM cash_locations WHERE code='W04-SHIFT-DRAWER'").getSingle();
      final locationId = location.read<String>('id');
      final auth = TestBusinessSessionContext();
      await expectLater(AccountingService.openCashDrawer(
        authorization: auth, drawerNo: 'W04-SHIFT', openingBalance: -0.01,
        cashLocationId: locationId), throwsArgumentError);
      await AccountingService.openCashDrawer(
        authorization: auth, drawerNo: 'W04-SHIFT', openingBalance: 100.00,
        cashLocationId: locationId, storeId: 'store-1', branchId: 'main');
      final sessionId = (await db.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id=? AND status='open'",
        variables: <Variable<Object>>[Variable<String>(locationId)]).getSingle()).read<String>('id');
      await AccountingService.closeCashDrawer(
        authorization: auth, sessionId: sessionId, countedCash: 93.00,
        closedBy: 'W04 tester');
      await expectLater(AccountingService.closeCashDrawer(
        authorization: auth, sessionId: sessionId, countedCash: 93.00,
        closedBy: 'W04 tester'), throwsStateError);
      final closed = await db.customSelect(
        'SELECT status,expected_cash,counted_cash,difference FROM cash_drawer_sessions WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(sessionId)]).getSingle();
      expect(closed.read<String>('status'), 'closed');
      expect(closed.read<double>('expected_cash'), 100);
      expect(closed.read<double>('counted_cash'), 93);
      expect(closed.read<double>('difference'), -7);
      final reconciliation = await db.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type='cash_reconciliation' AND reference_id=?",
        variables: <Variable<Object>>[Variable<String>(sessionId)]).getSingle();
      expect(reconciliation.read<int>('n'), 1);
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
      final invalidRows = await db.customSelect(
        "SELECT COUNT(*) AS n FROM cheques WHERE cheque_no='W04-BAD'").getSingle();
      expect(invalidRows.read<int>('n'), 0);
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

    test('posted deposit withdrawal and cash expense survive SQLite reopen', () async {
      final directory = await Directory.systemTemp.createTemp('w04-cash-restart-');
      final file = File('${directory.path}/cash.sqlite');
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      await _seedDrawer(db, balance: 100);
      final service = CashOperationService(db,
        authorization: TestBusinessSessionContext());
      await service.deposit(cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 20, idempotencyKey: 'w04-reopen-deposit');
      await service.withdrawal(cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 10, idempotencyKey: 'w04-reopen-withdrawal');
      await service.expense(cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_general_expenses', amount: 5, idempotencyKey: 'w04-reopen-expense');
      await db.close();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
        await directory.delete(recursive: true);
      });
      final rows = await db.customSelect('''
        SELECT operation_type,amount FROM cash_operations
        WHERE idempotency_key LIKE 'w04-reopen-%' ORDER BY operation_type
        ''').get();
      expect(rows, hasLength(3));
      expect(rows.map((r) => r.read<double>('amount')).toSet(), <double>{5,10,20});
      final location = await db.customSelect(
        "SELECT current_balance FROM cash_locations WHERE id='w04-drawer'").getSingle();
      expect(location.read<double>('current_balance'), 105);
      final ledger = await db.customSelect("""
        SELECT COUNT(*) AS n FROM cash_ledger_transactions
        WHERE reference_id IN (SELECT id FROM cash_operations WHERE idempotency_key LIKE 'w04-reopen-%')
        """).getSingle();
      expect(ledger.read<int>('n'), 3);
      expect(await CashLedgerService(db).list(cashDrawerSessionId: 'w04-shift'), hasLength(3));
    });

    test('cheque status survives closing and reopening the SQLite database', () async {
      final directory = await Directory.systemTemp.createTemp('w04-cheque-restart-');
      final file = File('${directory.path}/cash.sqlite');
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      await AccountingService.createCheque(
        chequeNo: 'W04-RESTART', direction: 'received', partyType: 'customer',
        partyId: 'cust-restart', partyName: 'Restart Customer', bankName: 'Bank',
        dueDate: DateTime.utc(2026, 9, 1), amount: 31.40);
      await db.close();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
        await directory.delete(recursive: true);
      });
      final row = await db.customSelect(
        "SELECT party_id,amount,status FROM cheques WHERE cheque_no='W04-RESTART'").getSingle();
      expect(row.read<String>('party_id'), 'cust-restart');
      expect(row.read<double>('amount'), 31.40);
      expect(row.read<String>('status'), 'pending');
    });

    test('cleared and bounced cheque states survive SQLite reopen', () async {
      final directory = await Directory.systemTemp.createTemp('w04-cheque-state-restart-');
      final file = File('${directory.path}/cash.sqlite');
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      await AccountingService.createCheque(chequeNo: 'W04-CLEAR-RESTART', direction: 'issued',
        partyType: 'supplier', partyId: 'supplier-1', partyName: 'Supplier', bankName: 'Bank',
        dueDate: DateTime.utc(2026, 9, 1), amount: 10);
      await AccountingService.createCheque(chequeNo: 'W04-BOUNCE-RESTART', direction: 'received',
        partyType: 'customer', partyId: 'customer-1', partyName: 'Customer', bankName: 'Bank',
        dueDate: DateTime.utc(2026, 9, 1), amount: 12);
      final clearId = (await db.customSelect("SELECT id FROM cheques WHERE cheque_no='W04-CLEAR-RESTART'").getSingle()).read<String>('id');
      final bounceId = (await db.customSelect("SELECT id FROM cheques WHERE cheque_no='W04-BOUNCE-RESTART'").getSingle()).read<String>('id');
      await AccountingService.settleCheque(chequeId: clearId);
      await AccountingService.bounceCheque(chequeId: bounceId, reason: 'NSF');
      await db.close();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
        await directory.delete(recursive: true);
      });
      final cleared = await db.customSelect('SELECT status FROM cheques WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(clearId)]).getSingle();
      final bounced = await db.customSelect('SELECT status,notes FROM cheques WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(bounceId)]).getSingle();
      expect(cleared.read<String>('status'), 'cleared');
      expect(bounced.read<String>('status'), 'bounced');
      expect(bounced.read<String>('notes'), contains('Bounced: NSF'));
    });

    test('concurrent cheque create retries do not duplicate the cheque number', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      Future<void> create() => AccountingService.createCheque(
        chequeNo: 'W04-REPLAY', direction: 'issued', partyType: 'supplier',
        partyId: 'w04-supplier', partyName: 'Supplier', bankName: 'Bank',
        dueDate: DateTime.utc(2026, 9, 1), amount: 44.10);
      await Future.wait(<Future<void>>[create(), create()]);
      final count = await db.customSelect(
        "SELECT COUNT(*) AS n FROM cheques WHERE cheque_no='W04-REPLAY'").getSingle();
      expect(count.read<int>('n'), 1);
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
      await Future.wait(<Future<void>>[
        AccountingService.settleCheque(chequeId: clearId),
        AccountingService.settleCheque(chequeId: clearId),
      ]);
      await AccountingService.bounceCheque(chequeId: clearId, reason: 'late return');
      final cleared = await db.customSelect('SELECT status,notes FROM cheques WHERE id=?', variables: <Variable<Object>>[Variable<String>(clearId)]).getSingle();
      expect(cleared.read<String>('status'), 'cleared');
      expect(cleared.read<String>('notes'), '');

      await AccountingService.createCheque(chequeNo: 'W04-BOUNCE', direction: 'received',
        partyType: 'customer', partyId: 'cust-2', partyName: 'Customer 2', bankName: 'Bank',
        dueDate: DateTime.utc(2026,9,1), amount: 22);
      final bounceId = (await db.customSelect("SELECT id FROM cheques WHERE cheque_no='W04-BOUNCE'").getSingle()).read<String>('id');
      await Future.wait(<Future<void>>[
        AccountingService.bounceCheque(chequeId: bounceId, reason: 'NSF'),
        AccountingService.bounceCheque(chequeId: bounceId, reason: 'NSF'),
      ]);
      await AccountingService.settleCheque(chequeId: bounceId);
      final bounced = await db.customSelect('SELECT status,notes FROM cheques WHERE id=?', variables: <Variable<Object>>[Variable<String>(bounceId)]).getSingle();
      expect(bounced.read<String>('status'), 'bounced');
      expect(bounced.read<String>('notes'), contains('Bounced: NSF'));
      expect(bounced.read<String>('notes').split('Bounced: NSF').length - 1, 1);
    });

    test('cash reversal survives SQLite reopen with original and inverse rows', () async {
      final directory = await Directory.systemTemp.createTemp('w04-reversal-restart-');
      final file = File('${directory.path}/cash.sqlite');
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      await _seedDrawer(db);
      final deposit = await CashOperationService(db,
        authorization: TestBusinessSessionContext()).deposit(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 6,
        idempotencyKey: 'w04-restart-reversal');
      await CashReversalService(db).reverseReference(
        referenceType: 'cash_deposit', referenceId: deposit.id,
        reason: 'persist reversal');
      await db.close();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
        await directory.delete(recursive: true);
      });
      final operation = await db.customSelect('SELECT status FROM cash_operations WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(deposit.id)]).getSingle();
      final rows = await db.customSelect(
        "SELECT direction,reversal_of_id FROM cash_ledger_transactions WHERE reference_id=? AND deleted_at=''",
        variables: <Variable<Object>>[Variable<String>(deposit.id)]).get();
      expect(operation.read<String>('status'), 'reversed');
      expect(rows, hasLength(2));
      expect(rows.where((row) => row.read<String>('reversal_of_id').isNotEmpty), hasLength(1));
    });

    test('cash expense reversal restores posted state and appends inverse ledger', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db, balance: 100);
      final operation = await CashOperationService(db,
        authorization: TestBusinessSessionContext()).expense(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_general_expenses', amount: 10,
        idempotencyKey: 'w04-expense-to-reverse');
      final reversed = await CashReversalService(db).reverseReference(
        referenceType: 'expense', referenceId: operation.id, reason: 'cancel test expense');
      expect(reversed, 1);
      final op = await db.customSelect('SELECT status,reversal_reason FROM cash_operations WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(operation.id)]).getSingle();
      expect(op.read<String>('status'), 'reversed');
      expect(op.read<String>('reversal_reason'), 'cancel test expense');
      final movements = await db.customSelect(
        "SELECT direction,amount,reversal_of_id FROM cash_ledger_transactions WHERE reference_id=? AND deleted_at='' ORDER BY reversal_of_id",
        variables: <Variable<Object>>[Variable<String>(operation.id)]).get();
      expect(movements, hasLength(2));
      expect(movements.map((r) => r.read<String>('direction')).toSet(), <String>{'in','out'});
      expect(movements.every((r) => r.read<double>('amount') == 10), isTrue);
      final journal = await db.customSelect(
        "SELECT status FROM journal_entries WHERE reference_type='expense' AND reference_id=? AND deleted_at=''",
        variables: <Variable<Object>>[Variable<String>(operation.id)]).get();
      expect(journal.map((r) => r.read<String>('status')).toSet(), containsAll(<String>{'posted','reversed'}));
      expect(await _balance(db), 100);
    });

    test('concurrent reversal requests append one opposite cash movement', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      final operation = await CashOperationService(db,
        authorization: TestBusinessSessionContext()).deposit(
        cashLocationId: 'w04-drawer', cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital', amount: 6,
        idempotencyKey: 'w04-reversal-target');
      final reversal = CashReversalService(db);
      final results = await Future.wait(<Future<int>>[
        reversal.reverseReference(referenceType: 'cash_deposit', referenceId: operation.id,
          reason: 'duplicate correction'),
        reversal.reverseReference(referenceType: 'cash_deposit', referenceId: operation.id,
          reason: 'duplicate correction'),
      ]);
      final rows = await db.customSelect(
        "SELECT direction,amount,reversal_of_id FROM cash_ledger_transactions WHERE reference_type IN ('cash_deposit','cash_deposit_reversal') AND reference_id=?",
        variables: <Variable<Object>>[Variable<String>(operation.id)]).get();
      expect(rows.where((r) => r.read<String>('reversal_of_id').isEmpty), hasLength(1));
      expect(rows.where((r) => r.read<String>('reversal_of_id').isNotEmpty), hasLength(1));
      expect(rows.first.read<double>('amount'), 6);
      expect(results.fold<int>(0, (sum, n) => sum + n), 1);
    });

    test('materialized legacy cash history can be reversed without moving live balance', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db, balance: 100);
      await db.customInsert('''
        INSERT INTO account_transactions
          (id,entity_type,created_at,updated_at,deleted_at,device_id,sync_status,store_id,branch_id,
           version,last_modified_by_device_id,sort_index,account_type,account_id,account_name,
           transaction_date,transaction_type,reference_id,reference_no,debit,credit,currency,payment_method,note)
        VALUES ('w04-legacy-reversal','account_transaction',?,?,'','dev-1','synced','store-1','main',
          1,'dev-1',1,'customer','customer-1','Customer',?,'paymentReceived','',
          'RC-W04-REVERSAL',0,11,'USD','Cash','historical cash')
        ''', variables: const <Variable<Object>>[
        Variable<String>(_now),Variable<String>(_now),Variable<String>(_now),
      ]);
      await PaymentVoucherService(db).backfillLegacyCashLedger();
      final result = await CashReversalService(db).reverseReference(
        referenceType: 'legacy_account_transaction',
        referenceId: 'w04-legacy-reversal', reason: 'correct legacy history');
      final rows = await db.customSelect(
        "SELECT direction,amount,reversal_of_id FROM cash_ledger_transactions WHERE reference_type IN ('legacy_account_transaction','legacy_account_transaction_reversal') AND reference_id='w04-legacy-reversal' ORDER BY reversal_of_id").get();
      expect(result, 1);
      expect(rows, hasLength(2));
      expect(rows.map((row) => row.read<String>('direction')).toSet(), <String>{'in','out'});
      expect(rows.every((row) => row.read<double>('amount') == 11), isTrue);
      expect(await _balance(db), 100);
    });

    test('cash history backfill failure leaves no orphan ledger row', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await db.customInsert('''
        INSERT INTO account_transactions
          (id,entity_type,created_at,updated_at,deleted_at,device_id,sync_status,store_id,branch_id,
           version,last_modified_by_device_id,sort_index,account_type,account_id,account_name,
           transaction_date,transaction_type,reference_id,reference_no,debit,credit,currency,payment_method,note)
        VALUES ('w04-orphan-legacy','account_transaction',?,?,'','dev-1','synced','store-1','main',
          1,'dev-1',1,'customer','cust-orphan','Customer',?,'paymentReceived','',
          'RC-W04-ORPHAN',0,5,'USD','Cash','legacy without cash drawer')
        ''', variables: const <Variable<Object>>[
        Variable<String>(_now),Variable<String>(_now),Variable<String>(_now),
      ]);
      await expectLater(PaymentVoucherService(db).backfillLegacyCashLedger(),
        throwsA(isA<Exception>()));
      final ledger = await db.customSelect(
        "SELECT COUNT(*) AS n FROM cash_ledger_transactions WHERE reference_id='w04-orphan-legacy'").getSingle();
      expect(ledger.read<int>('n'), 0);
      expect(await CashLedgerService(db).list(search: 'RC-W04-ORPHAN'), isEmpty);
    });

    test('cash materialization rerun preserves stable transaction count', () async {
      final directory = await Directory.systemTemp.createTemp('w04-materialization-restart-');
      final file = File('${directory.path}/cash.sqlite');
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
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
      await Future.wait(<Future<void>>[
        service.backfillLegacyCashLedger(),
        service.backfillLegacyCashLedger(),
      ]);
      final once = await db.customSelect("SELECT COUNT(*) AS n FROM cash_ledger_transactions WHERE reference_number='RC-W04'").getSingle();
      final overlappingResult = await db.customSelect('''
        SELECT id, type, direction, amount, reference_type, reference_id
        FROM cash_ledger_transactions
        WHERE reference_number = 'RC-W04' AND deleted_at = ''
      ''').getSingle();
      expect(overlappingResult.read<String>('id'),
          'legacy_account_payment_w04-legacy-cash');
      expect(overlappingResult.read<String>('type'), 'receipt');
      expect(overlappingResult.read<String>('direction'), 'in');
      expect(overlappingResult.read<double>('amount'), 9.99);
      expect(overlappingResult.read<String>('reference_type'),
          'legacy_account_transaction');
      expect(overlappingResult.read<String>('reference_id'), 'w04-legacy-cash');
      expect(await _balance(db), 100);
      await db.close();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
        await directory.delete(recursive: true);
      });
      await PaymentVoucherService(db).backfillLegacyCashLedger();
      final twice = await db.customSelect("SELECT COUNT(*) AS n FROM cash_ledger_transactions WHERE reference_number='RC-W04'").getSingle();
      expect(once.read<int>('n'), 1);
      expect(twice.read<int>('n'), 1);
      expect(await _balance(db), 100);
      final history = await CashLedgerService(db).list(
        cashLocationId: 'w04-drawer', search: 'RC-W04');
      expect(history.map((item) => item.id), contains('legacy_account_payment_w04-legacy-cash'));
    });

    test('phase seven missing cash location blocks receipt migration atomically', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await db.customInsert('''
        INSERT INTO account_transactions
          (id,entity_type,created_at,updated_at,deleted_at,device_id,sync_status,store_id,branch_id,
           version,last_modified_by_device_id,sort_index,account_type,account_id,account_name,
           transaction_date,transaction_type,reference_id,reference_no,debit,credit,currency,payment_method,note)
        VALUES ('w04-no-drawer-receipt','account_transaction',?,?,'','dev-1','synced','store-1','main',
          1,'dev-1',1,'customer','w04-customer','W04 customer',?,'paymentReceived','',
          'RC-W04-NODRAWER',0,50,'USD','Cash','legacy cash receipt')
        ''', variables: const <Variable<Object>>[
        Variable<String>(_now), Variable<String>(_now), Variable<String>(_now),
      ]);
      final report = await CashPhase7MigrationService(db).run();
      expect(report.hasErrors, isTrue);
      expect(report.issues.any((issue) => issue.type == 'missing_cash_location' ||
        issue.type == 'missing_receipt_cash_ledger'), isTrue);
      final run = await db.customSelect('SELECT status FROM cash_phase7_runs WHERE id=?',
        variables: <Variable<Object>>[Variable<String>(report.runId)]).getSingle();
      expect(run.read<String>('status'), 'blocked');
      final vouchers = await db.customSelect("SELECT COUNT(*) AS n FROM receipt_vouchers WHERE id='legacy_receipt_w04-no-drawer-receipt'").getSingle();
      final ledger = await db.customSelect("SELECT COUNT(*) AS n FROM cash_ledger_transactions WHERE reference_id='legacy_receipt_w04-no-drawer-receipt'").getSingle();
      expect(vouchers.read<int>('n'), 0);
      expect(ledger.read<int>('n'), 0);
    });

    test('cash phase seven migration replays legacy cash once', () async {
      final directory = await Directory.systemTemp.createTemp('w04-migration-restart-');
      final file = File('${directory.path}/cash.sqlite');
      var db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      await db.customInsert('''
        INSERT INTO cash_locations
          (id,code,name,type,account_id,is_default,is_active,current_balance,created_at,updated_at,store_id,branch_id,device_id)
        VALUES ('w04-migration-drawer','W04-MIG','Migration drawer','cash_drawer','acc_cash',1,1,321,?,?, 'store-1','main','dev-1')
        ''', variables: const <Variable<Object>>[Variable<String>(_now),Variable<String>(_now)]);
      await db.customInsert('''
        INSERT INTO account_transactions
          (id,entity_type,created_at,updated_at,deleted_at,device_id,sync_status,store_id,branch_id,
           version,last_modified_by_device_id,sort_index,account_type,account_id,account_name,
           transaction_date,transaction_type,reference_id,reference_no,debit,credit,currency,payment_method,note)
        VALUES ('w04-legacy-receipt','account_transaction',?,?,'','dev-1','synced','store-1','main',
          1,'dev-1',1,'customer','w04-customer','W04 customer',?,'paymentReceived','',
          'RC-W04-MIG',0,50,'USD','Cash','legacy cash receipt')
        ''', variables: const <Variable<Object>>[
        Variable<String>(_now), Variable<String>(_now), Variable<String>(_now),
      ]);
      await db.customInsert('''
        INSERT INTO account_transactions
          (id,entity_type,created_at,updated_at,deleted_at,device_id,sync_status,store_id,branch_id,
           version,last_modified_by_device_id,sort_index,account_type,account_id,account_name,
           transaction_date,transaction_type,reference_id,reference_no,debit,credit,currency,payment_method,note)
        VALUES
          ('w04-zero-receipt','account_transaction',?,?,'','dev-1','synced','store-1','main',
            1,'dev-1',2,'customer','w04-customer','W04 customer',?,'paymentReceived','',
            'RC-W04-ZERO',0,0,'USD','Cash','zero legacy cash receipt'),
          ('w04-deleted-receipt','account_transaction',?,?,'2026-01-01T00:00:00.000Z','dev-1','synced','store-1','main',
            1,'dev-1',3,'customer','w04-customer','W04 customer',?,'paymentReceived','',
            'RC-W04-DELETED',0,50,'USD','Cash','deleted legacy cash receipt')
        ''', variables: const <Variable<Object>>[
        Variable<String>(_now), Variable<String>(_now), Variable<String>(_now),
        Variable<String>(_now), Variable<String>(_now), Variable<String>(_now),
      ]);
      final migrations = await Future.wait(<Future<dynamic>>[
        CashPhase7MigrationService(db).run(),
        CashPhase7MigrationService(db).run(),
      ]);
      final first = migrations.first;
      await db.close();
      db = VentioDriftDatabase(NativeDatabase(file));
      await db.initializeFoundation();
      SqliteMigrationManager.useDatabaseForTesting(db);
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
        await directory.delete(recursive: true);
      });
      final second = await CashPhase7MigrationService(db).run();
      final voucherCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM receipt_vouchers WHERE id='legacy_receipt_w04-legacy-receipt'").getSingle();
      final ledgerCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM cash_ledger_transactions WHERE reference_id='legacy_receipt_w04-legacy-receipt' AND deleted_at='' ").getSingle();
      final location = await db.customSelect(
        "SELECT current_balance FROM cash_locations WHERE id='w04-migration-drawer'").getSingle();
      expect(first.legacyReceiptsFound, 1);
      expect(migrations.every((report) => !report.hasErrors), isTrue);
      expect(
        migrations.fold<int>(0, (sum, report) => sum + report.vouchersCreated),
        1,
      );
      expect(
        migrations.fold<int>(0, (sum, report) => sum + report.ledgerRowsCreated),
        1,
      );
      expect(voucherCount.read<int>('n'), 1);
      expect(ledgerCount.read<int>('n'), 1);
      final invalidVoucherCount = await db.customSelect('''
        SELECT COUNT(*) AS n FROM receipt_vouchers
        WHERE id IN ('legacy_receipt_w04-zero-receipt',
                     'legacy_receipt_w04-deleted-receipt')
      ''').getSingle();
      final invalidLedgerCount = await db.customSelect('''
        SELECT COUNT(*) AS n FROM cash_ledger_transactions
        WHERE reference_id IN ('legacy_receipt_w04-zero-receipt',
                               'legacy_receipt_w04-deleted-receipt')
          AND deleted_at = ''
      ''').getSingle();
      expect(invalidVoucherCount.read<int>('n'), 0);
      expect(invalidLedgerCount.read<int>('n'), 0);
      expect(second.vouchersCreated, 0);
      expect(second.ledgerRowsCreated, 0);
      expect(location.read<double>('current_balance'), 321);
      final migratedReceipt = await db.customSelect('''
        SELECT id, customer_id, amount, unallocated_amount, status
        FROM receipt_vouchers
        WHERE id = 'legacy_receipt_w04-legacy-receipt'
      ''').getSingle();
      expect(migratedReceipt.read<String>('customer_id'), 'w04-customer');
      expect(migratedReceipt.read<double>('amount'), 50);
      expect(migratedReceipt.read<double>('unallocated_amount'), 50);
      expect(migratedReceipt.read<String>('status'), 'posted');
      final migratedLedger = await db.customSelect('''
        SELECT id, type, direction, amount, reference_type, reference_id,
               cash_location_id
        FROM cash_ledger_transactions
        WHERE reference_type = 'receipt_voucher'
          AND reference_id = 'legacy_receipt_w04-legacy-receipt'
          AND deleted_at = ''
      ''').getSingle();
      expect(migratedLedger.read<String>('type'), 'receipt');
      expect(migratedLedger.read<String>('direction'), 'in');
      expect(migratedLedger.read<double>('amount'), 50);
      expect(migratedLedger.read<String>('reference_id'),
          migratedReceipt.read<String>('id'));
      expect(migratedLedger.read<String>('cash_location_id'),
          'w04-migration-drawer');
      final reversed = await CashReversalService(db).reverseReference(
        referenceType: 'receipt_voucher',
        referenceId: 'legacy_receipt_w04-legacy-receipt',
        reason: 'reverse migrated legacy receipt');
      expect(reversed, 1);
      final voucher = await db.customSelect(
        "SELECT status FROM receipt_vouchers WHERE id='legacy_receipt_w04-legacy-receipt'").getSingle();
      expect(voucher.read<String>('status'), 'reversed');
      final movements = await db.customSelect(
        "SELECT direction,reversal_of_id FROM cash_ledger_transactions WHERE reference_type IN ('receipt_voucher','receipt_voucher_reversal') AND reference_id='legacy_receipt_w04-legacy-receipt' AND deleted_at=''").get();
      expect(movements, hasLength(2));
      expect(movements.where((row) => row.read<String>('reversal_of_id').isNotEmpty), hasLength(1));
    });

    test('concurrent payment account creation retries keep one account record', () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      Future<void> create() => AccountingService.createPaymentAccount(
        name: 'W04 retry card', type: 'card', accountId: 'acc_cash',
        isDefault: true, storeId: 'store-1', branchId: 'main');
      await Future.wait(<Future<void>>[create(), create()]);
      final rows = await db.customSelect(
        "SELECT COUNT(*) AS n FROM payment_accounts WHERE name='W04 retry card'").getSingle();
      final defaults = await db.customSelect(
        "SELECT COUNT(*) AS n FROM payment_accounts WHERE type='card' AND is_default=1 AND deleted_at='' ").getSingle();
      expect(rows.read<int>('n'), 1);
      expect(defaults.read<int>('n'), 1);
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

    test('cash withdrawal reversal restores cash and preserves original rows',
        () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      final operation = await CashOperationService(
        db,
        authorization: TestBusinessSessionContext(),
      ).withdrawal(
        cashLocationId: 'w04-drawer',
        cashDrawerSessionId: 'w04-shift',
        counterpartAccountId: 'acc_owner_capital',
        amount: 25,
        idempotencyKey: 'w04-withdraw-reversal',
      );
      expect(await _balance(db), 75);
      expect(
        await CashReversalService(db).reverseReference(
          referenceType: 'cash_withdrawal',
          referenceId: operation.id,
          reason: 'W04 withdrawal correction',
          createdBy: 'W04 operator',
          createdByUserId: 'w04-user',
        ),
        1,
      );
      expect(await _balance(db), 100);
      final original = await db.customSelect(
        "SELECT id, type, direction FROM cash_ledger_transactions "
        "WHERE reference_type = 'cash_withdrawal' AND reference_id = ? "
        "AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(operation.id)],
      ).getSingle();
      final movements = await db.customSelect(
        'SELECT type, direction, reversal_of_id FROM cash_ledger_transactions '
        'WHERE id = ? OR reversal_of_id = ? ORDER BY created_at',
        variables: <Variable<Object>>[
          Variable<String>(original.read<String>('id')),
          Variable<String>(original.read<String>('id')),
        ],
      ).get();
      expect(movements, hasLength(2));
      expect(movements.first.read<String>('type'), 'cash_withdrawal');
      expect(movements.first.read<String>('direction'), 'out');
      expect(movements.last.read<String>('type'), 'reversal');
      expect(movements.last.read<String>('direction'), 'in');
      expect(
        movements.last.read<String>('reversal_of_id'),
        original.read<String>('id'),
      );
      final persistedOperation = await db.customSelect(
        'SELECT status FROM cash_operations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(operation.id)],
      ).getSingle();
      expect(persistedOperation.read<String>('status'), 'reversed');
    });

    test('concurrent cash withdrawals cannot spend the same drawer balance',
        () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      final service = CashOperationService(
        db,
        authorization: TestBusinessSessionContext(),
      );
      Future<Object> withdraw(String key) async {
        try {
          return await service.withdrawal(
            cashLocationId: 'w04-drawer',
            cashDrawerSessionId: 'w04-shift',
            counterpartAccountId: 'acc_owner_capital',
            amount: 60,
            idempotencyKey: key,
          );
        } catch (error) {
          return error;
        }
      }

      final results = await Future.wait<Object>(<Future<Object>>[
        withdraw('w04-withdraw-race-a'),
        withdraw('w04-withdraw-race-b'),
      ]);
      expect(results.whereType<CashOperationResult>(), hasLength(1));
      expect(await _balance(db), 40);
      final operations = await db.customSelect(
        "SELECT COUNT(*) AS n FROM cash_operations "
        "WHERE operation_type = 'cash_withdrawal'",
      ).getSingle();
      expect(operations.read<int>('n'), 1);
    });

    test('cash withdrawal ledger failure rolls back every posting row',
        () async {
      final db = await _db();
      addTearDown(() async {
        await db.close();
        SqliteMigrationManager.resetForTesting();
      });
      await _seedDrawer(db);
      await db.customStatement('''
        CREATE TEMP TRIGGER w04_reject_withdrawal_ledger
        BEFORE INSERT ON cash_ledger_transactions
        WHEN NEW.type = 'cash_withdrawal'
        BEGIN SELECT RAISE(ABORT, 'W04 injected withdrawal ledger failure'); END
      ''');
      await expectLater(
        CashOperationService(
          db,
          authorization: TestBusinessSessionContext(),
        ).withdrawal(
          cashLocationId: 'w04-drawer',
          cashDrawerSessionId: 'w04-shift',
          counterpartAccountId: 'acc_owner_capital',
          amount: 25,
          idempotencyKey: 'w04-withdraw-atomic',
        ),
        throwsA(anything),
      );
      expect(await _balance(db), 100);
      final operationCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM cash_operations "
        "WHERE idempotency_key = 'w04-withdraw-atomic'",
      ).getSingle();
      final ledgerCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM cash_ledger_transactions "
        "WHERE type = 'cash_withdrawal' "
        "AND idempotency_key = 'w04-withdraw-atomic:ledger'",
      ).getSingle();
      final journalCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries "
        "WHERE reference_type = 'cash_withdrawal' "
        "AND reference_id IN (SELECT id FROM cash_operations "
        "WHERE idempotency_key = 'w04-withdraw-atomic')",
      ).getSingle();
      expect(operationCount.read<int>('n'), 0);
      expect(ledgerCount.read<int>('n'), 0);
      expect(journalCount.read<int>('n'), 0);
      await db.customStatement('DROP TRIGGER w04_reject_withdrawal_ledger');
    });
  });
}
