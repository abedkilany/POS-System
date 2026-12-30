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
    'AUD-T01C-R17-A01-W2-ACC012-SYNC settlement delta reaches same-company receiver only',
    () async {
      final host = await support.readyPhase5SqliteStore();
      final identity = host.runtime.identity;
      await AccountingService.createCheque(
        chequeNo: 'R17-ACC012-SYNC',
        direction: 'received',
        partyType: 'supplier',
        partyId: 'r17-sync-supplier',
        partyName: 'R17 sync supplier',
        bankName: 'R17 sync bank',
        dueDate: DateTime.utc(2037, 10, 15),
        amount: 125,
        storeId: identity.storeId,
        branchId: identity.branchId,
      );
      final hostDb = SqliteMigrationManager.database!;
      final chequeId = (await hostDb.customSelect(
        "SELECT id FROM cheques WHERE cheque_no = 'R17-ACC012-SYNC'",
      ).getSingle())
          .read<String>('id');
      await host.sync.recordPhase8AccountingMutationForSync();
      final snapshotChunks = await host.sync.exportSnapshotChunks(
        kind: 'full_store',
      );
      final snapshot = jsonEncode(<String, Object?>{
        'snapshotChunks': snapshotChunks,
      });

      await AccountingService.settleCheque(
        chequeId: chequeId,
        settledBy: 'r17-sync-actor',
      );
      await host.sync.recordPhase8AccountingMutationForSync();
      final delta = host.sync.changes.lastWhere((event) {
        if (event.entityType != 'cash_accounting_delta') return false;
        final collections = event.payload['collections'] as Map;
        final rows = collections['cheques'] as List? ?? const <Object?>[];
        final auditRows =
            collections['accountingAuditLog'] as List? ?? const <Object?>[];
        return rows.any((item) {
          final row = item as Map;
          return row['id'] == chequeId && row['status'] == 'cleared';
        }) &&
            auditRows.any((item) {
              final row = item as Map;
              return row['entity_id'] == chequeId &&
                  row['action'] == 'clear_cheque';
            });
      });
      expect(delta.storeId, identity.storeId);

      final exported = host.sync.snapshotPayloadFromChunks(snapshotChunks);
      final exportedCheques = exported['cheques'] as List<dynamic>;
      expect(
        exportedCheques.any(
          (item) => (item as Map)['id'] == chequeId,
        ),
        isTrue,
      );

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

      final foreign = delta.copyWith(storeId: 'ST-R17-FOREIGN');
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
      expect(await chequeStatus(), 'cleared');
      final clearAudit = await clientDb.customSelect(
        """
        SELECT action FROM accounting_audit_log
        WHERE entity_type = 'cheque' AND entity_id = ?
          AND action = 'clear_cheque'
        """,
        variables: <Variable<Object>>[Variable<String>(chequeId)],
      ).get();
      expect(clearAudit, hasLength(1));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
