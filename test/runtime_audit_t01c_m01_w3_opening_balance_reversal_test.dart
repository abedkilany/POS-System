import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

Future<VentioDriftDatabase> _openM01W3Database() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  // AUD-T01C-M01-W3-ACC009-REVERSAL
  test('opening balance reversal preserves and compensates the original journal',
      () async {
    final database = await _openM01W3Database();
    addTearDown(() async {
      AccountingService.setMutationListener(null);
      await database.close();
      SqliteMigrationManager.resetForTesting();
    });

    await AccountingService.createCashLocation(
      name: 'M01 W3 reversal drawer',
      type: 'cash_drawer',
      code: 'M01-W3-OPENING-REVERSAL',
      accountId: 'acc_cash',
      storeId: 'm01-w3-store',
      branchId: 'main',
    );
    final location = await database.customSelect(
      "SELECT id, current_balance FROM cash_locations "
      "WHERE code = 'M01-W3-OPENING-REVERSAL' AND deleted_at = ''",
    ).getSingle();
    final locationId = location.read<String>('id');
    final referenceId = 'opening-balance-$locationId';
    expect(location.read<double>('current_balance'), 0);
    await AccountingService.recordOpeningCashLocationBalance(
      cashLocationId: locationId,
      amount: 23.45,
      storeId: 'm01-w3-store',
      branchId: 'main',
      createdBy: 'M01 W3 reversal actor',
      notes: 'opening balance reversal fixture',
    );
    final original = await database.customSelect(
      '''
      SELECT id, status FROM journal_entries
      WHERE reference_type = 'opening_balance' AND reference_id = ?
        AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[Variable<String>(referenceId)],
    ).getSingle();
    final originalId = original.read<String>('id');
    expect(original.read<String>('status'), 'posted');
    final openedLocation = await database.customSelect(
      'SELECT current_balance FROM cash_locations WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(locationId)],
    ).getSingle();
    expect(openedLocation.read<double>('current_balance'), 23.45);

    await AccountingService.reverseEntryForReference(
      referenceType: 'opening_balance',
      referenceId: referenceId,
      reason: 'M01 W3 opening balance correction',
      createdBy: 'M01 W3 reversal actor',
    );
    final reversedOriginal = await database.customSelect(
      'SELECT status, reversal_reason, reversed_by_entry_id '
      'FROM journal_entries WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(originalId)],
    ).getSingle();
    expect(reversedOriginal.read<String>('status'), 'reversed');
    expect(reversedOriginal.read<String>('reversal_reason'),
        'M01 W3 opening balance correction');
    final compensation = await database.customSelect(
      '''
      SELECT id, status, reversed_entry_id FROM journal_entries
      WHERE reversed_entry_id = ? AND deleted_at = '' AND status = 'posted'
      ''',
      variables: <Variable<Object>>[Variable<String>(originalId)],
    ).getSingle();
    expect(compensation.read<String>('reversed_entry_id'), originalId);
    expect(reversedOriginal.read<String>('reversed_by_entry_id'),
        compensation.read<String>('id'));
    final totals = await database.customSelect(
      '''
      SELECT COALESCE(SUM(debit), 0) AS debit,
             COALESCE(SUM(credit), 0) AS credit
      FROM journal_lines WHERE entry_id = ? AND deleted_at = ''
      ''',
      variables: <Variable<Object>>[
        Variable<String>(compensation.read<String>('id')),
      ],
    ).getSingle();
    expect(totals.read<double>('debit'), closeTo(23.45, 0.0001));
    expect(totals.read<double>('credit'), closeTo(23.45, 0.0001));

    await AccountingService.reverseEntryForReference(
      referenceType: 'opening_balance',
      referenceId: referenceId,
      reason: 'M01 W3 repeated reversal',
      createdBy: 'M01 W3 reversal actor',
    );
    final compensationCount = await database.customSelect(
      "SELECT COUNT(*) AS count FROM journal_entries "
      "WHERE reversed_entry_id = ? AND status = 'posted' AND deleted_at = ''",
      variables: <Variable<Object>>[Variable<String>(originalId)],
    ).getSingle();
    expect(compensationCount.read<int>('count'), 1);
    final restoredLocation = await database.customSelect(
      'SELECT current_balance FROM cash_locations WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(locationId)],
    ).getSingle();
    expect(restoredLocation.read<double>('current_balance'), 0);
  });
}
