// AUD-T01C-M01-W3-CSH006-NORMAL
// AUD-T01C-M01-W3-CSH006-CALCULATION
// AUD-T01C-M01-W3-CSH006-CROSS-MODULE
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

import 'support/test_business_session_context.dart';

const _createdAt = '2026-08-19T12:00:00.000Z';

Future<VentioDriftDatabase> _openM01W3Database() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cash expense posts one operation, ledger row, and balanced journal',
      () async {
    final database = await _openM01W3Database();
    addTearDown(() async {
      await database.close();
      SqliteMigrationManager.resetForTesting();
    });
    await database.customInsert('''
      INSERT INTO cash_locations
        (id, code, name, type, account_id, current_balance, created_at,
         updated_at, store_id, branch_id)
      VALUES ('m01-w3-expense-posting-drawer', 'M01-W3-EXPENSE-POST',
              'M01 W3 posting drawer', 'cash_drawer', 'acc_cash', 100, ?, ?,
              'm01-w3-store', 'main')
    ''', variables: <Variable<Object>>[
      const Variable<String>(_createdAt),
      const Variable<String>(_createdAt),
    ]);

    final result = await CashOperationService(
      database,
      authorization: TestBusinessSessionContext(),
    ).expense(
      cashLocationId: 'm01-w3-expense-posting-drawer',
      counterpartAccountId: 'acc_general_expenses',
      amount: 13.40,
      idempotencyKey: 'm01-w3-expense-posting',
      storeId: 'm01-w3-store',
      branchId: 'main',
    );

    final operation = await database.customSelect(
      'SELECT operation_type, amount, status, journal_entry_id '
      'FROM cash_operations WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(result.id)],
    ).getSingle();
    expect(operation.read<String>('operation_type'), 'expense');
    expect(operation.read<double>('amount'), 13.40);
    expect(operation.read<String>('status'), 'posted');
    expect(operation.read<String>('journal_entry_id'), result.journalEntryId);

    final location = await database.customSelect(
      "SELECT current_balance FROM cash_locations "
      "WHERE id = 'm01-w3-expense-posting-drawer'",
    ).getSingle();
    expect(location.read<double>('current_balance'), 86.60);
    final ledger = await database.customSelect(
      "SELECT amount, direction FROM cash_ledger_transactions "
      "WHERE reference_id = ? AND reference_type = 'expense'",
      variables: <Variable<Object>>[Variable<String>(result.id)],
    ).get();
    expect(ledger, hasLength(1));
    expect(ledger.single.read<double>('amount'), 13.40);
    expect(ledger.single.read<String>('direction'), 'out');

    final journalTotals = await database.customSelect(
      'SELECT COALESCE(SUM(debit), 0) AS debit, '
      'COALESCE(SUM(credit), 0) AS credit FROM journal_lines '
      'WHERE entry_id = ?',
      variables: <Variable<Object>>[
        Variable<String>(result.journalEntryId),
      ],
    ).getSingle();
    expect(journalTotals.read<double>('debit'), 13.40);
    expect(journalTotals.read<double>('credit'), 13.40);
    final journalLines = await database.customSelect(
      'SELECT account_id, debit, credit FROM journal_lines '
      'WHERE entry_id = ? ORDER BY account_id',
      variables: <Variable<Object>>[
        Variable<String>(result.journalEntryId),
      ],
    ).get();
    expect(journalLines, hasLength(2));
    final linesByAccount = <String, (double, double)>{
      for (final line in journalLines)
        line.read<String>('account_id'): (
          line.read<double>('debit'),
          line.read<double>('credit'),
        ),
    };
    expect(linesByAccount['acc_general_expenses'], (13.40, 0.0));
    expect(linesByAccount['acc_cash'], (0.0, 13.40));
  });
}
