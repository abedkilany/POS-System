import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('ACC-019 all-assets depreciation sync covers every asset', () async {
    final host = await support.readyPhase5SqliteStore();
    final identity = host.runtime.identity;
    final assetAccount = await AccountingService.createAccount(
      code: 'R17-ACC019-SYNC-ACCOUNT',
      name: 'R17 all-assets equipment account',
      type: 'asset',
      normalBalance: 'debit',
      subtype: 'fixed_equipment',
    );
    const assetCodes = <String>[
      'R17-ACC019-SYNC-A',
      'R17-ACC019-SYNC-B',
    ];
    for (final code in assetCodes) {
      await AccountingService.createFixedAsset(
        code: code,
        name: 'R17 all-assets sync $code',
        category: 'equipment',
        acquisitionDate: DateTime.utc(2026, 1, 1),
        purchaseValue: 240,
        usefulLifeMonths: 12,
        assetAccountId: assetAccount.id,
        paymentAccountId: 'acc_cash',
        storeId: identity.storeId,
        branchId: identity.branchId,
      );
    }
    final db = SqliteMigrationManager.database!;
    final assetRows = await db.customSelect(
      'SELECT id, code FROM fixed_assets WHERE code IN (?, ?) ORDER BY code',
      variables: const <Variable<Object>>[
        Variable<String>('R17-ACC019-SYNC-A'),
        Variable<String>('R17-ACC019-SYNC-B'),
      ],
    ).get();
    expect(assetRows, hasLength(2));
    final assetIds = assetRows.map((row) => row.read<String>('id')).toSet();
    expect(
      await AccountingService.runDepreciationForAllAssets(
        throughDate: DateTime.utc(2026, 1, 31),
      ),
      2,
    );
    await host.sync.recordPhase8AccountingMutationForSync();
    final chunks = await host.sync.exportSnapshotChunks(kind: 'full_store');
    final snapshot = jsonEncode(<String, Object?>{'snapshotChunks': chunks});
    final payload = host.sync.snapshotPayloadFromChunks(chunks);
    final snapshotSchedules = payload['fixedAssetDepreciation'] as List;
    final snapshotJanuary = snapshotSchedules.where((row) =>
        assetIds.contains((row as Map)['asset_id']) &&
        row['period_key'] == '2026-01' &&
        row['deleted_at'] == '');
    expect(snapshotJanuary, hasLength(2));
    final januaryScheduleIds = snapshotJanuary
        .map((row) => (row as Map)['id'].toString())
        .toSet();
    final snapshotJournals = payload['journalEntries'] as List;
    expect(
      snapshotJournals.where((row) =>
          (row as Map)['reference_type'] == 'fixed_asset_depreciation' &&
          januaryScheduleIds.contains(row['reference_id']) &&
          row['reference_no'].toString().endsWith('-2026-01')),
      hasLength(2),
    );
    final snapshotAudits = payload['accountingAuditLog'] as List;
    expect(
      snapshotAudits.where((row) =>
          (row as Map)['action'] == 'post_entry' &&
          januaryScheduleIds.contains(row['reference_id'])),
      hasLength(2),
    );

    expect(
      await AccountingService.runDepreciationForAllAssets(
        throughDate: DateTime.utc(2026, 2, 28),
      ),
      2,
    );
    await host.sync.recordPhase8AccountingMutationForSync();
    final delta = host.sync.changes.lastWhere((event) {
      if (event.entityType != 'cash_accounting_delta') return false;
      final collections = event.payload['collections'] as Map;
      return (collections['fixedAssetDepreciation'] as List? ?? []).where(
            (row) => (row as Map)['period_key'] == '2026-02',
          ).length ==
          2;
    });
    final deltaCollections = delta.payload['collections'] as Map;
    final deltaSchedules = deltaCollections['fixedAssetDepreciation'] as List;
    final februarySchedules = deltaSchedules.where((row) =>
        (row as Map)['period_key'] == '2026-02' &&
        assetIds.contains(row['asset_id']));
    expect(februarySchedules, hasLength(2));
    final februaryScheduleIds = februarySchedules
        .map((row) => (row as Map)['id'].toString())
        .toSet();
    final deltaJournals = deltaCollections['journalEntries'] as List? ?? [];
    expect(
      deltaJournals.where((row) =>
          (row as Map)['reference_type'] == 'fixed_asset_depreciation' &&
          row['reference_no'].toString().endsWith('-2026-02')),
      hasLength(2),
    );
    expect(
      (deltaCollections['accountingAuditLog'] as List? ?? []).where((row) =>
          (row as Map)['action'] == 'post_entry' &&
          februaryScheduleIds.contains(row['reference_id'])),
      hasLength(2),
    );
    expect(delta.storeId, identity.storeId);

    final hostDeviceId = identity.deviceId;
    await support.shutdownPhase5SqliteStoreForTesting();
    final client = await support.readyPhase5SqliteStore();
    await client.security.recoverOnlineStoreOwnerIdentity(
      storeId: identity.storeId,
      branchId: identity.branchId,
      storeName: 'R17 same-company all-assets receiver',
      username: 'owner',
      password: 'OwnerPass123',
      hostDeviceId: hostDeviceId,
      deviceRole: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    await client.sync.importSnapshotJson(snapshot);
    final receiverDb = SqliteMigrationManager.database!;
    Future<int> periodCount(String period) async =>
        (await receiverDb.customSelect(
          'SELECT COUNT(*) AS n FROM fixed_asset_depreciation WHERE period_key = ? AND asset_id IN (?, ?)',
          variables: <Variable<Object>>[
            Variable<String>(period),
            Variable<String>(assetRows[0].read<String>('id')),
            Variable<String>(assetRows[1].read<String>('id')),
          ],
        ).getSingle()).read<int>('n');
    expect(await periodCount('2026-01'), 2);
    expect(await periodCount('2026-02'), 0);
    await expectLater(
      client.sync.applyRemoteChanges(
        [delta.copyWith(storeId: 'ST-R17-FOREIGN')],
        markAppliedAsSynced: true,
      ),
      throwsStateError,
    );
    expect(await periodCount('2026-02'), 0);
    await client.sync.applyRemoteChanges([delta], markAppliedAsSynced: true);
    await client.sync.applyRemoteChanges([delta], markAppliedAsSynced: true);
    expect(await periodCount('2026-02'), 2);
    final receiverFebruaryAudit = await receiverDb.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'post_entry' AND reference_id IN (SELECT id FROM fixed_asset_depreciation WHERE period_key = '2026-02')",
    ).getSingle();
    expect(receiverFebruaryAudit.read<int>('n'), 2);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
