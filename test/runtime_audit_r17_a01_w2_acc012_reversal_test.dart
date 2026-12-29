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

  test(
    'AUD-T01C-R17-A01-W2-ACC012-REVERSAL cleared cheque has no supported reversal transition',
    () async {
      await AccountingService.createCheque(
        chequeNo: 'R17-ACC012-REVERSAL',
        direction: 'received',
        partyType: 'supplier',
        partyId: 'r17-supplier',
        partyName: 'R17 supplier',
        bankName: 'R17 bank',
        dueDate: DateTime.utc(2027, 1, 15),
        amount: 125,
        storeId: 'r17-store',
        branchId: 'r17-branch',
      );
      final cheque = await db.customSelect(
        "SELECT id FROM cheques WHERE cheque_no = 'R17-ACC012-REVERSAL'",
      ).getSingle();
      final chequeId = cheque.read<String>('id');

      await AccountingService.settleCheque(
        chequeId: chequeId,
        settledBy: 'r17-actor',
      );

      // Bounce is only defined for pending cheques. Calling it after clear is
      // a no-op, so it cannot serve as a compensating transition. The product
      // decision still needed is whether a mistaken clear may return to
      // pending or must enter a distinct void/correction state; neither is
      // inferred by this witness.
      await AccountingService.bounceCheque(
        chequeId: chequeId,
        reason: 'attempted correction after clear',
        actor: 'r17-actor',
      );

      final row = await db.customSelect(
        'SELECT status, notes FROM cheques WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).getSingle();
      final audit = await db.customSelect(
        """
        SELECT action, created_by, details
        FROM accounting_audit_log
        WHERE entity_type = 'cheque' AND entity_id = ?
        ORDER BY rowid
        """,
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).get();

      expect(row.read<String>('status'), 'cleared');
      expect(audit, hasLength(1));
      expect(audit.single.read<String>('action'), 'clear_cheque');
      expect(audit.single.read<String>('created_by'), 'r17-actor');
      expect(audit.single.read<String>('details'), 'R17-ACC012-REVERSAL');
    },
  );
}
