import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/snapshot/unified_snapshot.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/journal_entry.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;
import 'support/test_business_session_context.dart';

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'accounting mutations are present in the exported cash/accounting sync snapshot',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final created = await AccountingService.createAccount(
        code: 'W03-SNAPSHOT-NEW',
        name: 'W03 snapshot account before edit',
        type: 'expense',
        normalBalance: 'debit',
      );
      await AccountingService.updateAccount(
        accountId: created.id,
        code: created.code,
        name: 'W03 snapshot account after edit',
        type: 'expense',
        normalBalance: 'debit',
      );
      final inactive = await AccountingService.createAccount(
        code: 'W03-SNAPSHOT-INACTIVE',
        name: 'W03 inactive snapshot account',
        type: 'expense',
        normalBalance: 'debit',
      );
      await AccountingService.setAccountActive(
        accountId: inactive.id,
        active: false,
      );
      final deleted = await AccountingService.createAccount(
        code: 'W03-SNAPSHOT-DELETED',
        name: 'W03 deleted snapshot account',
        type: 'expense',
        normalBalance: 'debit',
      );
      await AccountingService.deleteAccount(deleted.id);
      await AccountingService.updateAccountRole(
        roleKey: 'sales_revenue',
        accountId: created.id,
      );
      await AccountingService.updateDefaultVatRatePercent(
        8.25,
        authorization: TestBusinessSessionContext(),
      );
      await AccountingService.createCashLocation(
        name: 'W03 default-role cash vault',
        type: 'main_vault',
        code: 'W03-DEFAULT-CASH',
      );
      final crossModuleAccount = await AccountingService.createAccount(
        code: 'W03-CASH-CHART',
        name: 'W03 account used by cash module',
        type: 'asset',
        normalBalance: 'debit',
        parentId: 'acc_cash',
      );
      await AccountingService.createCashLocation(
        name: 'W03 chart-linked cash vault',
        type: 'main_vault',
        code: 'W03-CHART-CASH',
        accountId: crossModuleAccount.id,
      );
      final database = SqliteMigrationManager.database!;
      final cashLocation = await database.customSelect(
        "SELECT id, account_id FROM cash_locations "
        "WHERE code = 'W03-DEFAULT-CASH'",
      ).getSingle();
      final cashAccount = await database.customSelect(
        'SELECT parent_id FROM accounts WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(cashLocation.data['account_id'].toString()),
        ],
      ).getSingle();
      expect(cashAccount.data['parent_id'], 'acc_cash');
      final chartLinkedLocation = await database.customSelect(
        "SELECT id, account_id FROM cash_locations WHERE code = 'W03-CHART-CASH'",
      ).getSingle();
      expect(chartLinkedLocation.data['account_id'], crossModuleAccount.id);
      final cashOperation = await CashOperationService(
        database,
        authorization: TestBusinessSessionContext(),
      ).deposit(
        cashLocationId: cashLocation.data['id'].toString(),
        counterpartAccountId: 'acc_owner_capital',
        amount: 17,
        idempotencyKey: 'W03-default-cash-role-probe',
      );
      final chartLinkedCashOperation = await CashOperationService(
        database,
        authorization: TestBusinessSessionContext(),
      ).deposit(
        cashLocationId: chartLinkedLocation.data['id'].toString(),
        counterpartAccountId: 'acc_owner_capital',
        amount: 8,
        idempotencyKey: 'W03-chart-account-cash-probe',
      );
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2037, 10, 2),
        description: 'W03 snapshot manual journal',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 26, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 26),
        ],
      );
      final sourceJournal = await database.customSelect(
        "SELECT id FROM journal_entries "
        "WHERE description = 'W03 snapshot manual journal' AND deleted_at = ''",
      ).getSingle();
      final replacementId = await AccountingService.editManualJournalEntry(
        activeEntryId: sourceJournal.data['id'].toString(),
        entryDate: DateTime.utc(2037, 10, 3),
        description: 'W03 snapshot replacement journal',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 29, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 29),
        ],
      );
      await AccountingService.createAccountingPeriod(
        name: 'W03 snapshot period',
        startDate: DateTime.utc(2037, 10, 1),
        endDate: DateTime.utc(2037, 10, 31),
      );
      final period = await database.customSelect(
        "SELECT id FROM accounting_periods WHERE name = 'W03 snapshot period'",
      ).getSingle();
      await AccountingService.closeAccountingPeriod(
        periodId: period.data['id'].toString(),
        closedBy: 'W03 sync test',
      );

      final chunks = await store.sync.exportSnapshotChunks(
        sectionIds: <String>{UnifiedSnapshotCatalog.cashAndAccounting.id},
      );
      final payload = store.sync.snapshotPayloadFromChunks(chunks);
      expect(
        payload.keys,
        containsAll(<String>[
          'accountingAccounts',
          'accountingSettings',
          'accountingPeriods',
          'journalEntries',
          'journalLines',
          'cashOperations',
        ]),
      );
      List<Map<String, dynamic>> rows(String key) =>
          (payload[key] as List<dynamic>)
              .map((item) => Map<String, dynamic>.from(item as Map))
              .toList(growable: false);
      final accounts = rows('accountingAccounts');
      final createdRow = accounts.singleWhere(
        (row) => row['id'] == created.id,
      );
      final inactiveRow = accounts.singleWhere(
        (row) => row['id'] == inactive.id,
      );
      final deletedRow = accounts.singleWhere(
        (row) => row['id'] == deleted.id,
      );
      expect(createdRow['name'], 'W03 snapshot account after edit');
      expect(inactiveRow['is_active'], 0);
      expect(deletedRow['deleted_at'], isNotEmpty);

      final settings = rows('accountingSettings');
      expect(
        settings.any(
          (row) =>
              row['key'] == 'role_sales_revenue_account_id' &&
              row['account_id'] == created.id,
        ),
        isTrue,
      );
      expect(
        settings.any(
          (row) =>
              row['key'] == 'default_vat_rate_percent' &&
              row['value'].toString() == '8.25',
        ),
        isTrue,
      );

      final entries = rows('journalEntries');
      expect(
        entries.any(
          (row) =>
              row['description'] == 'W03 snapshot manual journal' &&
              row['status'] == 'reversed',
        ),
        isTrue,
      );
      expect(
        entries.any(
          (row) =>
              row['id'] == replacementId &&
              row['description'] == 'W03 snapshot replacement journal' &&
              row['status'] == 'posted',
        ),
        isTrue,
      );
      expect(
        rows('accountingPeriods').any(
          (row) =>
              row['name'] == 'W03 snapshot period' &&
              row['status'] == 'closed',
        ),
        isTrue,
      );
      expect(
        rows('cashOperations').any((row) => row['id'] == cashOperation.id),
        isTrue,
      );
      expect(
        rows('cashOperations').any(
          (row) => row['id'] == chartLinkedCashOperation.id,
        ),
        isTrue,
      );
      final linkedCashRow = rows('cashOperations').singleWhere(
        (row) => row['id'] == chartLinkedCashOperation.id,
      );
      expect(
        linkedCashRow['cash_location_id'],
        chartLinkedLocation.data['id'],
      );
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'full store export includes both accounting master data collections',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await AccountingService.createSimpleMasterData(
        table: 'cost_centers',
        code: 'W03-EXPORT-CC',
        name: 'W03 export cost center',
      );
      await AccountingService.createSimpleMasterData(
        table: 'accounting_branches',
        code: 'W03-EXPORT-BR',
        name: 'W03 export branch',
      );
      final database = SqliteMigrationManager.database!;
      final stored = await database.customSelect(
        '''
        SELECT 'cost_center' AS kind, code, name FROM cost_centers
        WHERE code = 'W03-EXPORT-CC'
        UNION ALL
        SELECT 'branch' AS kind, code, name FROM accounting_branches
        WHERE code = 'W03-EXPORT-BR'
        ORDER BY kind
        ''',
      ).get();
      expect(stored, hasLength(2));

      final chunks = await store.sync.exportSnapshotChunks(kind: 'full_store');
      final payload = store.sync.snapshotPayloadFromChunks(chunks);
      expect((payload['costCenters'] as List).where((row) => (row as Map)['code'] == 'W03-EXPORT-CC'), hasLength(1));
      expect((payload['accountingBranches'] as List).where((row) => (row as Map)['code'] == 'W03-EXPORT-BR'), hasLength(1));
      final exportedCollections =
          chunks.map((chunk) => chunk['collection']).toList(growable: false);
      expect(exportedCollections, contains('costCenters'));
      expect(exportedCollections, contains('accountingBranches'));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'different-company client cannot import foreign accounting master data',
    () async {
      final host = await support.readyPhase5SqliteStore();
      await AccountingService.createSimpleMasterData(
        table: 'cost_centers',
        code: 'W03-FOREIGN-CC',
        name: 'W03 foreign cost center',
      );
      await AccountingService.createSimpleMasterData(
        table: 'accounting_branches',
        code: 'W03-FOREIGN-BR',
        name: 'W03 foreign branch',
      );
      final hostDeviceId = host.runtime.identity.deviceId;
      final chunks = await host.sync.exportSnapshotChunks(kind: 'full_store');
      final hostSnapshotJson = jsonEncode(<String, Object?>{
        'snapshotChunks': chunks,
      });

      await support.shutdownPhase5SqliteStoreForTesting();
      final otherCompanyClient = await support.readyPhase5SqliteStore();
      await otherCompanyClient.security.recoverOnlineStoreOwnerIdentity(
        storeId: 'ST-OTHER01',
        branchId: 'BR-OTHER01',
        storeName: 'Other Company',
        username: 'owner',
        password: 'OwnerPass123',
        hostDeviceId: hostDeviceId,
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.localOnly,
      );
      await expectLater(
        otherCompanyClient.sync.importSnapshotJson(hostSnapshotJson),
        throwsA(isA<StateError>()),
      );
      expect(otherCompanyClient.runtime.identity.storeId, 'ST-OTHER01');
      expect(otherCompanyClient.runtime.identity.branchId, 'BR-OTHER01');
      final clientDatabase = SqliteMigrationManager.database!;
      final foreignRows = await clientDatabase.customSelect(
        '''
        SELECT code FROM cost_centers WHERE code = 'W03-FOREIGN-CC'
        UNION ALL
        SELECT code FROM accounting_branches WHERE code = 'W03-FOREIGN-BR'
        ''',
      ).get();
      expect(foreignRows, isEmpty);
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test('ACC-015 ACC-021 ACC-022 same company receives master snapshot and later delta; foreign delta rejected', () async {
    final host = await support.readyPhase5SqliteStore();
    final identity = host.runtime.identity;
    await AccountingService.createSimpleMasterData(
      table: 'cost_centers', code: 'R15-SNAP-CC', name: 'Snapshot center');
    await AccountingService.createSimpleMasterData(
      table: 'accounting_branches', code: 'R15-SNAP-BR', name: 'Snapshot branch');
    await host.sync.recordPhase8AccountingMutationForSync();
    final chunks = await host.sync.exportSnapshotChunks(kind: 'full_store');
    final snapshot = jsonEncode(<String, Object?>{'snapshotChunks': chunks});
    await AccountingService.createSimpleMasterData(
      table: 'cost_centers', code: 'R15-DELTA-CC', name: 'Delta center');
    await AccountingService.createSimpleMasterData(
      table: 'accounting_branches', code: 'R15-DELTA-BR', name: 'Delta branch');
    await host.sync.recordPhase8AccountingMutationForSync();
    final delta = host.sync.changes.lastWhere((event) {
      if (event.entityType != 'cash_accounting_delta') return false;
      final collections = event.payload['collections'] as Map;
      return (collections['costCenters'] as List? ?? []).any(
          (row) => (row as Map)['code'] == 'R15-DELTA-CC') &&
          (collections['accountingBranches'] as List? ?? []).any(
          (row) => (row as Map)['code'] == 'R15-DELTA-BR');
    });
    expect(delta.storeId, identity.storeId);
    await support.shutdownPhase5SqliteStoreForTesting();
    final client = await support.readyPhase5SqliteStore();
    await client.security.recoverOnlineStoreOwnerIdentity(
      storeId: identity.storeId, branchId: identity.branchId,
      storeName: 'Phase 5 Store', username: 'owner', password: 'OwnerPass123',
      hostDeviceId: identity.deviceId, deviceRole: DeviceRole.client,
      syncMode: SyncMode.localOnly);
    await client.sync.importSnapshotJson(snapshot);
    final db = SqliteMigrationManager.database!;
    Future<List<String>> codes() async => (await db.customSelect("""
      SELECT code FROM cost_centers WHERE code LIKE 'R15-%'
      UNION ALL
      SELECT code FROM accounting_branches WHERE code LIKE 'R15-%'
      ORDER BY code
      """).get()).map((row) => row.data['code'].toString()).toList();
    expect(await codes(), ['R15-SNAP-BR', 'R15-SNAP-CC']);
    final foreign = delta.copyWith(storeId: 'ST-R15-FOREIGN');
    await expectLater(client.sync.applyRemoteChanges([foreign],
      markAppliedAsSynced: true), throwsStateError);
    expect(await codes(), ['R15-SNAP-BR', 'R15-SNAP-CC']);
    await client.sync.applyRemoteChanges([delta], markAppliedAsSynced: true);
    expect(await codes(), ['R15-DELTA-BR', 'R15-DELTA-CC', 'R15-SNAP-BR', 'R15-SNAP-CC']);
    await client.sync.applyRemoteChanges([delta], markAppliedAsSynced: true);
    expect(await codes(), ['R15-DELTA-BR', 'R15-DELTA-CC', 'R15-SNAP-BR', 'R15-SNAP-CC']);
  }, timeout: const Timeout(Duration(minutes: 3)));

  test('ACC-011 created cheque and audit sync in same-company snapshot and delta', () async {
    final host = await support.readyPhase5SqliteStore();
    final identity = host.runtime.identity;
    Future<void> createCheque(String number) => AccountingService.createCheque(
          chequeNo: number,
          direction: 'issued',
          partyType: 'supplier',
          partyId: 'r17-supplier',
          partyName: 'R17 cheque supplier',
          bankName: 'R17 bank',
          dueDate: DateTime.utc(2027, 1, 15),
          amount: 125.50,
          notes: 'ACC-011 sync witness',
          storeId: identity.storeId,
          branchId: identity.branchId,
        );

    await createCheque('R17-ACC011-SNAPSHOT');
    await host.sync.recordPhase8AccountingMutationForSync();
    final chunks = await host.sync.exportSnapshotChunks(kind: 'full_store');
    final snapshot = jsonEncode(<String, Object?>{'snapshotChunks': chunks});
    final snapshotPayload = host.sync.snapshotPayloadFromChunks(chunks);
    final snapshotCheques = snapshotPayload['cheques'] as List;
    expect(
      snapshotCheques.where((row) =>
          (row as Map)['cheque_no'] == 'R17-ACC011-SNAPSHOT'),
      hasLength(1),
    );
    final snapshotAudit = snapshotPayload['accountingAuditLog'] as List;
    expect(
      snapshotAudit.where((row) =>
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
      (deltaCollections['accountingAuditLog'] as List? ?? []).where(
        (row) => (row as Map)['action'] == 'create_cheque' &&
            (row as Map)['details'] == 'R17-ACC011-DELTA',
      ),
      hasLength(1),
    );
    expect(delta.storeId, identity.storeId);

    final hostDeviceId = identity.deviceId;
    await support.shutdownPhase5SqliteStoreForTesting();
    final client = await support.readyPhase5SqliteStore();
    await client.security.recoverOnlineStoreOwnerIdentity(
      storeId: identity.storeId,
      branchId: identity.branchId,
      storeName: 'R17 same-company receiver',
      username: 'owner',
      password: 'OwnerPass123',
      hostDeviceId: hostDeviceId,
      deviceRole: DeviceRole.client,
      syncMode: SyncMode.localOnly,
    );
    await client.sync.importSnapshotJson(snapshot);
    final db = SqliteMigrationManager.database!;
    Future<int> chequeCount(String number) async =>
        (await db.customSelect(
          'SELECT COUNT(*) AS n FROM cheques WHERE cheque_no = ?',
          variables: <Variable<Object>>[Variable<String>(number)],
        ).getSingle()).read<int>('n');
    expect(await chequeCount('R17-ACC011-SNAPSHOT'), 1);
    expect(await chequeCount('R17-ACC011-DELTA'), 0);
    final snapshotAuditRows = await db.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'create_cheque' AND details = 'R17-ACC011-SNAPSHOT'",
    ).getSingle();
    expect(snapshotAuditRows.read<int>('n'), 1);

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
    final deltaAuditRows = await db.customSelect(
      "SELECT COUNT(*) AS n FROM accounting_audit_log WHERE action = 'create_cheque' AND details = 'R17-ACC011-DELTA'",
    ).getSingle();
    expect(deltaAuditRows.read<int>('n'), 1);
  }, timeout: const Timeout(Duration(minutes: 3)));

}
