import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'ACC-013.sync remote apply restores bounce audit but not cheque state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.sync.ensureLoaded();
      final database = SqliteMigrationManager.database!;
      await AccountingService.createCheque(
        chequeNo: 'M01-W1-ACC013-SYNC',
        direction: 'received',
        partyType: 'supplier',
        partyId: 'm01-w1-acc013-supplier',
        partyName: 'M01 W1 sync fixture supplier',
        bankName: 'Audit Bank',
        dueDate: DateTime.utc(2026, 12, 31),
        amount: 42.75,
        notes: 'Cheque state before bounce',
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      );
      final cheque = await database.customSelect(
        'SELECT id FROM cheques WHERE cheque_no = ?',
        variables: const <Variable<Object>>[
          Variable<String>('M01-W1-ACC013-SYNC'),
        ],
      ).getSingle();
      final chequeId = cheque.read<String>('id');

      await LocalDatabaseService.setString(
        'phase8_accounting_sync_cursor_v1',
        DateTime.utc(2000).toIso8601String(),
      );
      await AccountingService.bounceCheque(
        chequeId: chequeId,
        reason: 'receiver sync fixture',
        actor: 'M01 W1 test operator',
      );
      final senderCheque = await database.customSelect(
        'SELECT status, notes FROM cheques WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).getSingle();
      expect(senderCheque.data['status'], 'bounced');
      expect(
        senderCheque.data['notes'],
        'Cheque state before bounce\nBounced: receiver sync fixture',
      );
      await store.sync.recordPhase8AccountingMutationForSync();

      final delta = store.sync.changes
          .where((change) => change.entityType == 'cash_accounting_delta')
          .last;
      final collections = delta.payload['collections'] as Map;
      expect(collections.containsKey('cheques'), isFalse);
      final auditRows = collections['accountingAuditLog'] as List<dynamic>;
      expect(
        auditRows.whereType<Map>().any(
          (row) =>
              row['action'] == 'bounce_cheque' &&
              row['entity_id'] == chequeId &&
              row['details'] == 'receiver sync fixture',
        ),
        isTrue,
      );

      // Represent a receiving database whose cheque remains at its original
      // pending state and has not yet received the source audit event.
      await database.customUpdate(
        "UPDATE cheques SET status = 'pending', notes = ? WHERE id = ?",
        variables: <Variable<Object>>[
          const Variable<String>('Cheque state before bounce'),
          Variable<String>(chequeId),
        ],
      );
      await database.customStatement(
        "DELETE FROM accounting_audit_log WHERE action = 'bounce_cheque' AND entity_id = ?",
        <Object?>[chequeId],
      );
      await store.sync.applyRemoteChanges([delta]);

      final receivedCheque = await database.customSelect(
        'SELECT status, notes FROM cheques WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).getSingle();
      final receivedAudit = await database.customSelect(
        "SELECT action, entity_id, details FROM accounting_audit_log WHERE action = 'bounce_cheque' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).get();
      expect(receivedCheque.data['status'], 'pending');
      expect(receivedCheque.data['notes'], 'Cheque state before bounce');
      expect(receivedAudit, hasLength(1));
      expect(receivedAudit.single.data['details'], 'receiver sync fixture');
    },
  );
}
