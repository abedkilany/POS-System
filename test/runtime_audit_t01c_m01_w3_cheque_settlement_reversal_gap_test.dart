// AUD-T01C-M01-W3-ACC012-REVERSAL-GAP
import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('settled cheque has no supported compensating transition', () async {
    final db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
    addTearDown(() async {
      await db.close();
      SqliteMigrationManager.resetForTesting();
    });

    await AccountingService.createCheque(
      chequeNo: 'M01-W3-ACC012-REVERSAL-GAP',
      direction: 'issued',
      partyType: 'supplier',
      partyId: 'm01-w3-acc012-supplier',
      partyName: 'M01 W3 settlement reversal supplier',
      bankName: 'M01 W3 Bank',
      dueDate: DateTime.utc(2030, 5, 18),
      amount: 41.25,
    );
    final created = await db.customSelect(
      "SELECT id, status, notes FROM cheques "
      "WHERE cheque_no = 'M01-W3-ACC012-REVERSAL-GAP'",
    ).getSingle();
    final chequeId = created.read<String>('id');
    expect(created.read<String>('status'), 'pending');
    await AccountingService.settleCheque(chequeId: chequeId);
    await AccountingService.bounceCheque(
      chequeId: chequeId,
      reason: 'attempted compensating transition',
    );

    final afterAttempt = await db.customSelect(
      'SELECT id, amount, status, notes FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    expect(afterAttempt.read<String>('id'), chequeId);
    expect(afterAttempt.read<double>('amount'), 41.25);
    expect(afterAttempt.read<String>('status'), 'cleared');
    expect(afterAttempt.read<String>('notes'), created.read<String>('notes'));
    final linkedJournals = await db.customSelect(
      'SELECT COUNT(*) AS n FROM journal_entries WHERE reference_id = ?',
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    expect(linkedJournals.read<int>('n'), 0);
  });
}
