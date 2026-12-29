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
    'AUD-T01C-R17-A01-W2-ACC013-REVERSAL bounced cheque preserves its original reason and audit',
    () async {
      await AccountingService.createCheque(
        chequeNo: 'R17-ACC013-REVERSAL',
        direction: 'received',
        partyType: 'customer',
        partyId: 'r17-customer',
        partyName: 'R17 customer',
        bankName: 'R17 bank',
        dueDate: DateTime.utc(2037, 10, 16),
        amount: 125,
        notes: 'original cheque note',
        storeId: 'r17-store',
        branchId: 'r17-branch',
      );
      final cheque = await db.customSelect(
        "SELECT id FROM cheques WHERE cheque_no = 'R17-ACC013-REVERSAL'",
      ).getSingle();
      final chequeId = cheque.read<String>('id');

      await AccountingService.bounceCheque(
        chequeId: chequeId,
        reason: 'signature mismatch',
        actor: 'r17-actor',
      );
      // The existing settle and bounce methods both accept pending only.
      // Repeating or switching the terminal action is therefore a no-op.
      // This preserves the current history, but does not decide whether a
      // bounced cheque may return to pending or clear after re-presentation.
      await AccountingService.bounceCheque(
        chequeId: chequeId,
        reason: 'replacement reason',
        actor: 'r17-actor',
      );
      await AccountingService.settleCheque(
        chequeId: chequeId,
        settledBy: 'r17-actor',
      );

      final row = await db.customSelect(
        'SELECT status, notes FROM cheques WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).getSingle();
      final audit = await db.customSelect(
        """
        SELECT action, details, created_by
        FROM accounting_audit_log
        WHERE entity_type = 'cheque' AND entity_id = ?
        ORDER BY rowid
        """,
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).get();

      expect(row.read<String>('status'), 'bounced');
      expect(
        row.read<String>('notes'),
        'original cheque note\nBounced: signature mismatch',
      );
      expect(audit, hasLength(1));
      expect(audit.single.read<String>('action'), 'bounce_cheque');
      expect(audit.single.read<String>('details'), 'signature mismatch');
      expect(audit.single.read<String>('created_by'), 'r17-actor');
    },
  );
}
