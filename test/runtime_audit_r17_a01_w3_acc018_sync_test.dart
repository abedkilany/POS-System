import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('ACC-018 one-asset depreciation sync preserves soft-deletion state',
      () async {
    final host = await support.readyPhase5SqliteStore();
    final identity = host.runtime.identity;
    final assetAccount = await AccountingService.createAccount(
      code: 'R17-ACC018-SYNC-ACCOUNT',
      name: 'R17 depreciation equipment account',
      type: 'asset',
      normalBalance: 'debit',
      subtype: 'fixed_equipment',
    );
    await AccountingService.createFixedAsset(
      code: 'R17-ACC018-SYNC-ASSET',
      name: 'R17 depreciation sync asset',
      category: 'equipment',
      acquisitionDate: DateTime.utc(2026, 1, 1),
      purchaseValue: 240,
      usefulLifeMonths: 12,
      assetAccountId: assetAccount.id,
      paymentAccountId: 'acc_cash',
      storeId: identity.storeId,
      branchId: identity.branchId,
    );
    final db = SqliteMigrationManager.database!;
    final assetIdRow = await db.customSelect(
      'SELECT id FROM fixed_assets WHERE code = ?',
      variables: const <Variable<Object>>[
        Variable<String>('R17-ACC018-SYNC-ASSET'),
      ],
    ).getSingle();
    final assetId = assetIdRow.read<String>('id');
    expect(
      await AccountingService.runDepreciationForAsset(
        assetId: assetId,
        throughDate: DateTime.utc(2026, 1, 31),
      ),
      1,
    );
    await host.sync.recordPhase8AccountingMutationForSync();
    final chunks = await host.sync.exportSnapshotChunks(kind: 'full_store');
    final snapshot = jsonEncode(<String, Object?>{'snapshotChunks': chunks});
    final payload = host.sync.snapshotPayloadFromChunks(chunks);
    final snapshotSchedules = payload['fixedAssetDepreciation'] as List;
    expect(
      snapshotSchedules.where((row) =>
          (row as Map)['asset_id'] == assetId &&
          row['period_key'] == '2026-01' &&
          row['deleted_at'] == ''),
      hasLength(1),
    );
    final snapshotJournalRows = payload['journalEntries'] as List;
    expect(
      snapshotJournalRows.where((row) =>
          (row as Map)['reference_type'] == 'fixed_asset_depreciation' &&
          row['reference_no'].toString().endsWith('-2026-01')),
      hasLength(1),
    );
    final snapshotAuditRows = payload['accountingAuditLog'] as List;
    expect(
      snapshotAuditRows.where((row) =>
          (row as Map)['action'] == 'post_entry' &&
          row['reference_id'] == snapshotSchedules.single['id']),
      hasLength(1),
    );

    expect(
      await AccountingService.runDepreciationForAsset(
        assetId: assetId,
        throughDate: DateTime.utc(2026, 2, 28),
      ),
      1,
    );
    await AccountingService.reverseAssetDepreciation(
      assetId: assetId,
      reason: 'R17 sync soft-delete witness',
    );
    await host.sync.recordPhase8AccountingMutationForSync();
    final delta = host.sync.changes.lastWhere((event) {
      if (event.entityType != 'cash_accounting_delta') return false;
      final collections = event.payload['collections'] as Map;
      return (collections['fixedAssetDepreciation'] as List? ?? []).any(
        (row) => (row as Map)['asset_id'] == assetId &&
            row['period_key'] == '2026-02' &&
            (row['deleted_at'] as String).isNotEmpty,
      );
    });
    final deltaCollections = delta.payload['collections'] as Map;
    final deltaSchedules = deltaCollections['fixedAssetDepreciation'] as List;
    expect(
      deltaSchedules.where((row) =>
          (row as Map)['asset_id'] == assetId &&
          (row['deleted_at'] as String).isNotEmpty),
      hasLength(2),
    );
    expect(
      (deltaCollections['journalEntries'] as List? ?? []).where(
        (row) => (row as Map)['reference_type'] ==
                'fixed_asset_depreciation' &&
            row['reference_no'].toString().endsWith('-2026-02'),
      ),
      hasLength(1),
    );
    expect(
      (deltaCollections['accountingAuditLog'] as List? ?? []).where(
        (row) => (row as Map)['action'] == 'reverse_fixed_asset_depreciation' &&
            row['reference_id'] == assetId,
      ),
      hasLength(2),
    );
    expect(delta.storeId, identity.storeId);

    final hostDeviceId = identity.deviceId;
    await support.shutdownPhase5SqliteStoreForTesting();
    final client = await support.readyPhase5SqliteStore();
    await client.security.recoverOnlineStoreOwnerIdentity(
      storeId: identity.storeId,
      branchId: identity.branchId,
      storeName: 'R17 same-company depreciation receiver',
      username: 'owner',
      password: 'OwnerPass123',
      hostDeviceId: hostDeviceId,
      deviceRole: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    await client.sync.importSnapshotJson(snapshot);
    final receiverDb = SqliteMigrationManager.database!;
    Future<String> deletedAt(String period) async => (await receiverDb.customSelect(
          'SELECT deleted_at FROM fixed_asset_depreciation WHERE asset_id = ? AND period_key = ?',
          variables: <Variable<Object>>[
            Variable<String>(assetId),
            Variable<String>(period),
          ],
        ).getSingleOrNull())?.read<String>('deleted_at') ?? 'missing';
    expect(await deletedAt('2026-01'), '');
    expect(await deletedAt('2026-02'), 'missing');
    await expectLater(
      client.sync.applyRemoteChanges(
        [delta.copyWith(storeId: 'ST-R17-FOREIGN')],
        markAppliedAsSynced: true,
      ),
      throwsStateError,
    );
    expect(await deletedAt('2026-01'), '');
    expect(await deletedAt('2026-02'), 'missing');
    await client.sync.applyRemoteChanges([delta], markAppliedAsSynced: true);
    await client.sync.applyRemoteChanges([delta], markAppliedAsSynced: true);
    expect(await deletedAt('2026-01'), isNotEmpty);
    expect(await deletedAt('2026-02'), isNotEmpty);
    final receivedJournalCount = await receiverDb.customSelect(
      "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'fixed_asset_depreciation'",
    ).getSingle();
    expect(receivedJournalCount.read<int>('n'), 2);
    final receivedReversalAuditCount = await receiverDb.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'reverse_fixed_asset_depreciation' AND reference_id = ?",
      variables: <Variable<Object>>[Variable<String>(assetId)],
    ).getSingle();
    expect(receivedReversalAuditCount.read<int>('n'), 2);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
