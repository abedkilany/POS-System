import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sync_change.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-R17-A01-W2-ACC013-SYNC bounced cheque delta reaches same-company receiver only',
    () async {
      final host = await support.readyPhase5SqliteStore();
      final identity = host.runtime.identity;
      await AccountingService.createCheque(
        chequeNo: 'R17-ACC013-SYNC',
        direction: 'received',
        partyType: 'customer',
        partyId: 'r17-sync-customer',
        partyName: 'R17 sync customer',
        bankName: 'R17 sync bank',
        dueDate: DateTime.utc(2037, 10, 16),
        amount: 125,
        storeId: identity.storeId,
        branchId: identity.branchId,
      );
      final hostDb = SqliteMigrationManager.database!;
      final chequeId = (await hostDb.customSelect(
        "SELECT id FROM cheques WHERE cheque_no = 'R17-ACC013-SYNC'",
      ).getSingle())
          .read<String>('id');
      await host.sync.recordPhase8AccountingMutationForSync();
      final snapshotChunks = await host.sync.exportSnapshotChunks(
        kind: 'full_store',
      );
      final snapshot = jsonEncode(<String, Object?>{
        'snapshotChunks': snapshotChunks,
      });

      await AccountingService.bounceCheque(
        chequeId: chequeId,
        reason: 'signature mismatch',
        actor: 'r17-sync-actor',
      );
      await host.sync.recordPhase8AccountingMutationForSync();
      final delta = host.sync.changes.lastWhere((event) {
        if (event.entityType != 'cash_accounting_delta') return false;
        final collections = event.payload['collections'] as Map;
        final chequeRows = collections['cheques'] as List? ?? const <Object?>[];
        final auditRows =
            collections['accountingAuditLog'] as List? ?? const <Object?>[];
        return chequeRows.any((item) {
              final row = item as Map;
              return row['id'] == chequeId &&
                  row['status'] == 'bounced' &&
                  row['notes'].toString().contains('Bounced: signature mismatch');
            }) &&
            auditRows.any((item) {
              final row = item as Map;
              return row['entity_id'] == chequeId &&
                  row['action'] == 'bounce_cheque' &&
                  row['details'] == 'signature mismatch';
            });
      });
      expect(delta.storeId, identity.storeId);

      await support.shutdownPhase5SqliteStoreForTesting();
      final client = await support.readyPhase5SqliteStore();
      await client.security.recoverOnlineStoreOwnerIdentity(
        storeId: identity.storeId,
        branchId: identity.branchId,
        storeName: 'R17 accounting sync store',
        username: 'owner',
        password: 'OwnerPass123',
        hostDeviceId: identity.deviceId,
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.localOnly,
      );
      await client.sync.importSnapshotJson(snapshot);
      final clientDb = SqliteMigrationManager.database!;
      Future<String> chequeStatus() async => (await clientDb.customSelect(
            'SELECT status FROM cheques WHERE id = ?',
            variables: <Variable<Object>>[Variable<String>(chequeId)],
          ).getSingle())
              .read<String>('status');
      expect(await chequeStatus(), 'pending');

      final foreign = delta.copyWith(storeId: '${identity.storeId}-FOREIGN');
      await expectLater(
        client.sync.applyRemoteChanges(<SyncChange>[foreign],
            markAppliedAsSynced: true),
        throwsStateError,
      );
      expect(await chequeStatus(), 'pending');

      await client.sync.applyRemoteChanges(<SyncChange>[delta],
          markAppliedAsSynced: true);
      await client.sync.applyRemoteChanges(<SyncChange>[delta],
          markAppliedAsSynced: true);
      expect(await chequeStatus(), 'bounced');
      final bouncedCheque = await clientDb.customSelect(
        'SELECT notes FROM cheques WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).getSingle();
      expect(
        bouncedCheque.read<String>('notes'),
        '\nBounced: signature mismatch',
      );
      final bounceAudit = await clientDb.customSelect(
        """
        SELECT details FROM accounting_audit_log
        WHERE entity_type = 'cheque' AND entity_id = ?
          AND action = 'bounce_cheque'
        """,
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).get();
      expect(bounceAudit, hasLength(1));
      expect(bounceAudit.single.read<String>('details'), 'signature mismatch');
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
