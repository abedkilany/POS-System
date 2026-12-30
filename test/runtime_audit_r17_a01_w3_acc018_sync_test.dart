import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ACC-018 one-asset depreciation sync preserves soft-deletion state',
      () async {
    final hostFixture = await M03Fixture.open();
    final host = hostFixture.store;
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
    final db = hostFixture.database;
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

    await hostFixture.close();
    final receiver = await M03Fixture.open(
      role: DeviceRole.client,
      pairedHostDeviceId: identity.deviceId,
    );
    final client = receiver.store;
    expect(identical(receiver.database, hostFixture.database), isFalse);
    await client.sync.importSnapshotJson(snapshot);
    final receiverDb = receiver.database;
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
    for (final period in ['2026-01', '2026-02']) {
      final tombstone = await deletedAt(period);
      expect(tombstone, isNot('missing'));
      expect(tombstone, isNotEmpty);
      final linked = await receiverDb.customSelect(
        'SELECT d.id, d.amount, j.reference_id, j.status '
        'FROM fixed_asset_depreciation d JOIN journal_entries j ON j.id = d.journal_entry_id '
        'WHERE d.asset_id = ? AND d.period_key = ?',
        variables: <Variable<Object>>[
          Variable<String>(assetId),
          Variable<String>(period),
        ],
      ).getSingle();
      expect(linked.read<String>('reference_id'), linked.read<String>('id'));
      expect(linked.read<double>('amount'), 20);
      expect(linked.read<String>('status'), 'reversed');
    }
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
