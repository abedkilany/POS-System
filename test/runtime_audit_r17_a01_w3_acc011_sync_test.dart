import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('ACC-011 cheque creation syncs in snapshot and same-company delta',
      () async {
    final host = await support.readyPhase5SqliteStore();
    final identity = host.runtime.identity;

    Future<void> createCheque(String chequeNo) => AccountingService.createCheque(
          chequeNo: chequeNo,
          direction: 'received',
          partyType: 'customer',
          partyId: 'r17-customer',
          partyName: 'R17 cheque customer',
          bankName: 'R17 test bank',
          dueDate: DateTime.utc(2026, 7, 1),
          amount: 375,
          notes: 'R17 cheque synchronization witness',
          storeId: identity.storeId,
          branchId: identity.branchId,
        );

    await createCheque('R17-ACC011-SNAPSHOT');
    await host.sync.recordPhase8AccountingMutationForSync();
    final chunks = await host.sync.exportSnapshotChunks(kind: 'full_store');
    final snapshot = jsonEncode(<String, Object?>{'snapshotChunks': chunks});
    final payload = host.sync.snapshotPayloadFromChunks(chunks);
    final snapshotCheques = payload['cheques'] as List;
    expect(
      snapshotCheques.where(
        (row) => (row as Map)['cheque_no'] == 'R17-ACC011-SNAPSHOT',
      ),
      hasLength(1),
    );
    final snapshotAudits = payload['accountingAuditLog'] as List;
    expect(
      snapshotAudits.where((row) =>
          (row as Map)['action'] == 'create_cheque' &&
          (row as Map)['details'] == 'R17-ACC011-SNAPSHOT'),
      hasLength(1),
    );

    await createCheque('R17-ACC011-DELTA');
    await host.sync.recordPhase8AccountingMutationForSync();
    final delta = host.sync.changes.lastWhere((event) {
      if (event.entityType != 'cash_accounting_delta') return false;
      final collections = event.payload['collections'] as Map;
      return (collections['cheques'] as List? ?? []).any(
        (row) => (row as Map)['cheque_no'] == 'R17-ACC011-DELTA',
      );
    });
    final deltaCollections = delta.payload['collections'] as Map;
    expect(
      (deltaCollections['accountingAuditLog'] as List? ?? []).where((row) =>
          (row as Map)['action'] == 'create_cheque' &&
          (row as Map)['details'] == 'R17-ACC011-DELTA'),
      hasLength(1),
    );
    expect(delta.storeId, identity.storeId);

    final hostDeviceId = identity.deviceId;
    await support.shutdownPhase5SqliteStoreForTesting();
    final client = await support.readyPhase5SqliteStore();
    await client.security.recoverOnlineStoreOwnerIdentity(
      storeId: identity.storeId,
      branchId: identity.branchId,
      storeName: 'R17 same-company cheque receiver',
      username: 'owner',
      password: 'OwnerPass123',
      hostDeviceId: hostDeviceId,
      deviceRole: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    await client.sync.importSnapshotJson(snapshot);
    final db = SqliteMigrationManager.database!;
    Future<int> chequeCount(String chequeNo) async =>
        (await db.customSelect(
          'SELECT COUNT(*) AS n FROM cheques WHERE cheque_no = ?',
          variables: <Variable<Object>>[Variable<String>(chequeNo)],
        ).getSingle())
            .read<int>('n');
    expect(await chequeCount('R17-ACC011-SNAPSHOT'), 1);
    expect(await chequeCount('R17-ACC011-DELTA'), 0);

    await expectLater(
      client.sync.applyRemoteChanges(
        [delta.copyWith(storeId: 'ST-R17-FOREIGN')],
        markAppliedAsSynced: true,
      ),
      throwsStateError,
    );
    expect(await chequeCount('R17-ACC011-DELTA'), 0);
    await client.sync.applyRemoteChanges([delta], markAppliedAsSynced: true);
    expect(await chequeCount('R17-ACC011-DELTA'), 1);
    final receivedDeltaAudit = await db.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'create_cheque' AND details = 'R17-ACC011-DELTA'",
    ).getSingle();
    expect(receivedDeltaAudit.read<int>('n'), 1);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
