import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  late VentioDriftDatabase db;

  setUp(() async {
    db = VentioDriftDatabase(NativeDatabase.memory());
    await db.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(db);
  });

  tearDown(() async {
    await SqliteMigrationManager.resetForTesting();
  });

  test('failed settlement audit leaves the cheque pending', () async {
    await AccountingService.createCheque(
      chequeNo: 'R12-ACC012-SETTLE',
      direction: 'received',
      partyType: 'supplier',
      partyId: 'r12-supplier',
      partyName: 'R12 supplier',
      bankName: 'R12 bank',
      dueDate: DateTime.utc(2026, 12, 1),
      amount: 125,
      storeId: 'r12-store',
      branchId: 'r12-branch',
    );
    final cheque = await db.customSelect(
      "SELECT id FROM cheques WHERE cheque_no = 'R12-ACC012-SETTLE'",
    ).getSingle();
    final chequeId = cheque.read<String>('id');
    final before = await db.customSelect(
      'SELECT * FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    await db.customStatement('''
      CREATE TRIGGER fail_r12_cheque_clear_audit
      BEFORE INSERT ON accounting_audit_log
      WHEN NEW.entity_type = 'cheque' AND NEW.action = 'clear_cheque'
      BEGIN
        SELECT RAISE(ABORT, 'injected cheque settlement audit failure');
      END;
      ''');

    await expectLater(
      AccountingService.settleCheque(chequeId: chequeId),
      throwsA(isA<Exception>()),
    );

    final status = await db.customSelect(
      'SELECT status FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[
        Variable<String>(chequeId),
      ],
    ).getSingle();
    final clearAuditCount = await db.customSelect(
      "SELECT COUNT(*) AS count FROM accounting_audit_log WHERE entity_type = 'cheque' AND entity_id = ? AND action = 'clear_cheque'",
      variables: <Variable<Object>>[
        Variable<String>(chequeId),
      ],
    ).getSingle();

    expect(status.read<String>('status'), 'pending');
    expect(clearAuditCount.read<int>('count'), 0);
    final afterFailure = await db.customSelect(
      'SELECT * FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    expect(afterFailure.data, before.data);

    await db.customStatement('DROP TRIGGER fail_r12_cheque_clear_audit');
    await AccountingService.settleCheque(chequeId: chequeId);
    final afterRetry = await db.customSelect(
      'SELECT status, notes FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    expect(afterRetry.read<String>('status'), 'cleared');
    final retryAudit = await db.customSelect(
      "SELECT COUNT(*) AS count FROM accounting_audit_log WHERE entity_type = 'cheque' AND entity_id = ? AND action = 'clear_cheque'",
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    expect(retryAudit.read<int>('count'), 1);
  });
}
