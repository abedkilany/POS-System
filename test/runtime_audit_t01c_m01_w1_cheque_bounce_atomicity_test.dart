import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'ACC-013.failure_atomicity bounce audit failure leaves a bounced cheque without audit',
    () async {
      await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      await AccountingService.createCheque(
        chequeNo: 'M01-W1-BOUNCE-ATOMICITY',
        direction: 'received',
        partyType: 'supplier',
        partyId: 'm01-w1-bounce-atomicity-supplier',
        partyName: 'M01 W1 bounce atomicity supplier',
        bankName: 'M01 W1 bank',
        dueDate: DateTime.utc(2026, 12, 25),
        amount: 40.25,
        notes: 'original cheque note',
      );
      final cheque = await db.customSelect(
        'SELECT id FROM cheques WHERE cheque_no = ?',
        variables: const <Variable<Object>>[
          Variable<String>('M01-W1-BOUNCE-ATOMICITY'),
        ],
      ).getSingle();
      final chequeId = cheque.read<String>('id');
      await db.customStatement('''
        CREATE TRIGGER m01_w1_reject_bounce_audit
        BEFORE INSERT ON accounting_audit_log
        WHEN NEW.action = 'bounce_cheque' AND NEW.entity_id = '$chequeId'
        BEGIN
          SELECT RAISE(ABORT, 'M01 W1 injected bounce audit failure');
        END
        ''');
      addTearDown(() => db.customStatement(
          'DROP TRIGGER IF EXISTS m01_w1_reject_bounce_audit'));

      await expectLater(
        AccountingService.bounceCheque(
          chequeId: chequeId,
          reason: 'signature mismatch',
          actor: 'M01 W1 test actor',
        ),
        throwsA(anything),
      );

      final after = await db.customSelect(
        'SELECT status, notes FROM cheques WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).getSingle();
      final auditCount = await db.customSelect(
        "SELECT COUNT(*) AS row_count FROM accounting_audit_log "
        "WHERE action = 'bounce_cheque' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).getSingle();
      expect(after.read<String>('status'), 'bounced');
      expect(
        after.read<String>('notes'),
        'original cheque note\nBounced: signature mismatch',
      );
      expect(auditCount.read<int>('row_count'), 0);
      final visible = await AccountingService.listCheques();
      final visibleCheque = visible.singleWhere((item) => item.id == chequeId);
      expect(visibleCheque.status, 'bounced');
    },
  );
}
