import 'dart:convert';

import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('ACC-017 fixed asset creation syncs in snapshot and same-company delta',
      () async {
    final hostFixture = await M03Fixture.open();
    final host = hostFixture.store;
    final identity = host.runtime.identity;
    final assetAccount = await AccountingService.createAccount(
      code: 'R17-ACC017-SYNC-ACCOUNT',
      name: 'R17 sync equipment account',
      type: 'asset',
      normalBalance: 'debit',
      subtype: 'fixed_equipment',
    );
    Future<void> createAsset(String code) => AccountingService.createFixedAsset(
          code: code,
          name: 'R17 sync asset $code',
          category: 'equipment',
          acquisitionDate: DateTime.utc(2026, 7, 1),
          purchaseValue: 245,
          usefulLifeMonths: 12,
          assetAccountId: assetAccount.id,
          paymentAccountId: 'acc_cash',
          storeId: identity.storeId,
          branchId: identity.branchId,
        );

    await createAsset('R17-ACC017-SNAPSHOT');
    await host.sync.recordPhase8AccountingMutationForSync();
    final chunks = await host.sync.exportSnapshotChunks(kind: 'full_store');
    final snapshot = jsonEncode(<String, Object?>{'snapshotChunks': chunks});
    final payload = host.sync.snapshotPayloadFromChunks(chunks);
    final snapshotAssets = payload['fixedAssets'] as List;
    expect(
      snapshotAssets.where((row) =>
          (row as Map)['code'] == 'R17-ACC017-SNAPSHOT'),
      hasLength(1),
    );
    final snapshotJournalRows = payload['journalEntries'] as List;
    expect(
      snapshotJournalRows.where((row) =>
          (row as Map)['reference_type'] == 'fixed_asset' &&
          (row as Map)['reference_no'] == 'R17-ACC017-SNAPSHOT'),
      hasLength(1),
    );
    final snapshotAuditRows = payload['accountingAuditLog'] as List;
    expect(
      snapshotAuditRows.where((row) =>
          (row as Map)['action'] == 'create_fixed_asset' &&
          (row as Map)['details'].toString().contains('R17-ACC017-SNAPSHOT')),
      hasLength(1),
    );

    await createAsset('R17-ACC017-DELTA');
    await host.sync.recordPhase8AccountingMutationForSync();
    final delta = host.sync.changes.lastWhere((event) {
      if (event.entityType != 'cash_accounting_delta') return false;
      final collections = event.payload['collections'] as Map;
      return (collections['fixedAssets'] as List? ?? []).any(
        (row) => (row as Map)['code'] == 'R17-ACC017-DELTA',
      );
    });
    final deltaCollections = delta.payload['collections'] as Map;
    expect(
      (deltaCollections['journalEntries'] as List? ?? []).where(
        (row) => (row as Map)['reference_type'] == 'fixed_asset' &&
            (row as Map)['reference_no'] == 'R17-ACC017-DELTA',
      ),
      hasLength(1),
    );
    expect(
      (deltaCollections['accountingAuditLog'] as List? ?? []).where(
        (row) => (row as Map)['action'] == 'create_fixed_asset' &&
            (row as Map)['details'].toString().contains('R17-ACC017-DELTA'),
      ),
      hasLength(1),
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
    final db = receiver.database;
    Future<void> expectBalancedAcquisition(String code) async {
      final lines = await db.customSelect(
        "SELECT a.purchase_value, j.id AS journal_id, l.account_id, l.debit, l.credit "
        "FROM fixed_assets a JOIN journal_entries j "
        "ON j.reference_type = 'fixed_asset' AND j.reference_id = a.id "
        "JOIN journal_lines l ON l.entry_id = j.id "
        "WHERE a.code = ? AND j.deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(code)],
      ).get();
      expect(lines, hasLength(2));
      expect(lines.map((line) => line.read<String>('journal_id')).toSet(), hasLength(1));
      expect(lines.map((line) => line.read<double>('purchase_value')), everyElement(245));
      final debit = lines.singleWhere((line) => line.read<double>('debit') > 0);
      final credit = lines.singleWhere((line) => line.read<double>('credit') > 0);
      expect(debit.read<String>('account_id'), assetAccount.id);
      expect(debit.read<double>('debit'), 245);
      expect(credit.read<String>('account_id'), 'acc_cash');
      expect(credit.read<double>('credit'), 245);
    }

    Future<int> assetCount(String code) async =>
        (await db.customSelect(
          'SELECT COUNT(*) AS n FROM fixed_assets WHERE code = ?',
          variables: <Variable<Object>>[Variable<String>(code)],
        ).getSingle()).read<int>('n');
    expect(await assetCount('R17-ACC017-SNAPSHOT'), 1);
    await expectBalancedAcquisition('R17-ACC017-SNAPSHOT');
    expect(await assetCount('R17-ACC017-DELTA'), 0);
    final receivedSnapshotAudit = await db.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'create_fixed_asset' AND details LIKE '%R17-ACC017-SNAPSHOT%'",
    ).getSingle();
    expect(receivedSnapshotAudit.read<int>('n'), 1);

    await expectLater(
      client.sync.applyRemoteChanges(
        [delta.copyWith(storeId: 'ST-R17-FOREIGN')],
        markAppliedAsSynced: true,
      ),
      throwsStateError,
    );
    expect(await assetCount('R17-ACC017-DELTA'), 0);
    await client.sync.applyRemoteChanges([delta], markAppliedAsSynced: true);
    await client.sync.applyRemoteChanges([delta], markAppliedAsSynced: true);
    expect(await assetCount('R17-ACC017-DELTA'), 1);
    await expectBalancedAcquisition('R17-ACC017-DELTA');
    final receivedDeltaAudit = await db.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'create_fixed_asset' AND details LIKE '%R17-ACC017-DELTA%'",
    ).getSingle();
    expect(receivedDeltaAudit.read<int>('n'), 1);
  }, timeout: const Timeout(Duration(minutes: 3)));
}
