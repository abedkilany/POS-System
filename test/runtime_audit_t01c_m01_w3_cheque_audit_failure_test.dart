import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'phase5_manufacturing_transfer_test.dart' as phase5;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('cheque remains persisted when its audit insert fails', () async {
    await phase5.readyPhase5SqliteStore();
    AccountingService.setMutationListener(null);
    addTearDown(() async {
      AccountingService.setMutationListener(null);
      await phase5.shutdownPhase5SqliteStoreForTesting();
    });
    final db = SqliteMigrationManager.database!;
    await db.customStatement('''
      CREATE TEMP TRIGGER m01w3_fail_cheque_audit
      BEFORE INSERT ON accounting_audit_log
      WHEN NEW.action = 'create_cheque'
      BEGIN
        SELECT RAISE(ABORT, 'M01 W3 injected cheque audit failure');
      END
      ''');

    try {
      await expectLater(
        AccountingService.createCheque(
          chequeNo: 'M01W3-AUDIT-FAIL',
          direction: 'issued',
          partyType: 'supplier',
          partyId: 'm01w3-audit-failure-supplier',
          partyName: 'M01 W3 Audit Failure Supplier',
          bankName: 'M01 W3 Test Bank',
          dueDate: DateTime.utc(2026, 8, 26),
          amount: 18.75,
        ),
        throwsA(predicate<Object>((error) =>
            error.toString().contains('M01 W3 injected cheque audit failure'))),
      );
    } finally {
      await db.customStatement('DROP TRIGGER m01w3_fail_cheque_audit');
    }

    final chequeCount = await db.customSelect(
      "SELECT COUNT(*) AS n FROM cheques WHERE cheque_no = 'M01W3-AUDIT-FAIL'",
    ).getSingle();
    final auditCount = await db.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log "
      "WHERE action = 'create_cheque' AND details = 'M01W3-AUDIT-FAIL'",
    ).getSingle();
    expect(chequeCount.read<int>('n'), 1);
    expect(auditCount.read<int>('n'), 0);
  });
}
