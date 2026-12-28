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

  test('failed bounce audit leaves cheque status and notes unchanged', () async {
    await AccountingService.createCheque(
      chequeNo: 'R12-ACC013-BOUNCE',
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
      "SELECT id FROM cheques WHERE cheque_no = 'R12-ACC013-BOUNCE'",
    ).getSingle();
    final chequeId = cheque.read<String>('id');
    final before = await db.customSelect(
      'SELECT * FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    await db.customStatement('''
      CREATE TRIGGER fail_r12_cheque_bounce_audit
      BEFORE INSERT ON accounting_audit_log
      WHEN NEW.entity_type = 'cheque' AND NEW.action = 'bounce_cheque'
      BEGIN
        SELECT RAISE(ABORT, 'injected cheque bounce audit failure');
      END;
      ''');

    await expectLater(
      AccountingService.bounceCheque(chequeId: chequeId, reason: 'R12 return'),
      throwsA(isA<Exception>()),
    );

    final chequeAfterFailure = await db.customSelect(
      'SELECT status, notes FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[
        Variable<String>(chequeId),
      ],
    ).getSingle();
    final bounceAuditCount = await db.customSelect(
      "SELECT COUNT(*) AS count FROM accounting_audit_log WHERE entity_type = 'cheque' AND entity_id = ? AND action = 'bounce_cheque'",
      variables: <Variable<Object>>[
        Variable<String>(chequeId),
      ],
    ).getSingle();

    expect(chequeAfterFailure.read<String>('status'), 'pending');
    expect(chequeAfterFailure.read<String>('notes'), isEmpty);
    expect(bounceAuditCount.read<int>('count'), 0);
    final afterFailure = await db.customSelect(
      'SELECT * FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    expect(afterFailure.data, before.data);

    await db.customStatement('DROP TRIGGER fail_r12_cheque_bounce_audit');
    await AccountingService.bounceCheque(chequeId: chequeId, reason: 'R12 return');
    final afterRetry = await db.customSelect(
      'SELECT status, notes FROM cheques WHERE id = ?',
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    expect(afterRetry.read<String>('status'), 'bounced');
    expect(afterRetry.read<String>('notes'), '\nBounced: R12 return');
    final retryAudit = await db.customSelect(
      "SELECT COUNT(*) AS count FROM accounting_audit_log WHERE entity_type = 'cheque' AND entity_id = ? AND action = 'bounce_cheque'",
      variables: <Variable<Object>>[Variable<String>(chequeId)],
    ).getSingle();
    expect(retryAudit.read<int>('count'), 1);
  });
}
