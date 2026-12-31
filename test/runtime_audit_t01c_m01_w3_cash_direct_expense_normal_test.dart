import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

import 'support/test_business_session_context.dart';

const _fixtureTime = '2026-08-19T12:00:00.000Z';
const _drawerId = 'm01-w3-csh006-drawer';
const _sessionId = 'm01-w3-csh006-session';
const _storeId = 'm01-w3-csh006-store';
const _branchId = 'm01-w3-csh006-branch';
const _amount = 18.45;

Future<VentioDriftDatabase> _openDatabase() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-M01-W3-CSH006-NORMAL posts direct cash expense to drawer and journal',
    () async {
      // AUD-T01C-M01-W3-CSH006-CROSS_MODULE
      final database = await _openDatabase();
      addTearDown(() async {
        await database.close();
        SqliteMigrationManager.resetForTesting();
      });
      await database.customInsert('''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, 'M01-W3-CSH006', 'M01 W3 direct expense drawer',
                'cash_drawer', 'acc_cash', 75.25, ?, ?, ?, ?, 'm01-w3-device')
      ''', variables: <Variable<Object>>[
        const Variable<String>(_drawerId),
        const Variable<String>(_fixtureTime),
        const Variable<String>(_fixtureTime),
        const Variable<String>(_storeId),
        const Variable<String>(_branchId),
      ]);
      await database.customInsert('''
        INSERT INTO cash_drawer_sessions
          (id, drawer_no, cash_location_id, opened_at, status, opening_balance,
           expected_cash, store_id, branch_id)
        VALUES (?, 'M01-W3-CSH006-SHIFT', ?, ?, 'open', 75.25, 75.25, ?, ?)
      ''', variables: <Variable<Object>>[
        const Variable<String>(_sessionId),
        const Variable<String>(_drawerId),
        const Variable<String>(_fixtureTime),
        const Variable<String>(_storeId),
        const Variable<String>(_branchId),
      ]);

      final result = await CashOperationService(
        database,
        authorization: TestBusinessSessionContext(),
      ).expense(
        cashLocationId: _drawerId,
        cashDrawerSessionId: _sessionId,
        counterpartAccountId: 'acc_general_expenses',
        amount: _amount,
        notes: 'M01 W3 direct cash expense fixture',
        createdBy: 'M01 W3 auditor',
        createdByUserId: 'm01-w3-auditor',
        deviceId: 'm01-w3-device',
        branchId: _branchId,
        storeId: _storeId,
        idempotencyKey: 'm01-w3-csh006-normal-once',
      );

      final operation = await database.customSelect(
        'SELECT operation_type, amount, cash_location_id, cash_drawer_session_id, '
        'journal_entry_id, store_id, branch_id FROM cash_operations '
        'WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(result.id)],
      ).getSingle();
      expect(operation.read<String>('operation_type'), 'expense');
      expect(operation.read<double>('amount'), _amount);
      expect(operation.read<String>('cash_location_id'), _drawerId);
      expect(operation.read<String>('cash_drawer_session_id'), _sessionId);
      expect(operation.read<String>('journal_entry_id'), result.journalEntryId);
      expect(operation.read<String>('store_id'), _storeId);
      expect(operation.read<String>('branch_id'), _branchId);

      final ledger = await database.customSelect(
        "SELECT direction, amount, cash_location_id, reference_id "
        "FROM cash_ledger_transactions WHERE reference_id = ? "
        "AND reference_type = 'expense'",
        variables: <Variable<Object>>[Variable<String>(result.id)],
      ).getSingle();
      expect(ledger.read<String>('direction'), 'out');
      expect(ledger.read<double>('amount'), _amount);
      expect(ledger.read<String>('cash_location_id'), _drawerId);
      expect(ledger.read<String>('reference_id'), result.id);

      final journalLines = await database.customSelect(
        'SELECT jl.account_id, jl.debit, jl.credit FROM journal_entries je '
        'JOIN journal_lines jl ON jl.entry_id = je.id '
        "WHERE je.reference_type = 'expense' AND je.reference_id = ? "
        'ORDER BY jl.line_no',
        variables: <Variable<Object>>[Variable<String>(result.id)],
      ).get();
      expect(journalLines, hasLength(2));
      expect(journalLines[0].read<String>('account_id'), 'acc_general_expenses');
      expect(journalLines[0].read<double>('debit'), _amount);
      expect(journalLines[0].read<double>('credit'), 0);
      expect(journalLines[1].read<String>('account_id'), 'acc_cash');
      expect(journalLines[1].read<double>('debit'), 0);
      expect(journalLines[1].read<double>('credit'), _amount);

      final persistedDrawer = await database.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(_drawerId)],
      ).getSingle();
      expect(persistedDrawer.read<double>('current_balance'), 56.80);
    },
  );
}
