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
    'full store export confirms accounting master data has no sync collection',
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
      expect(payload.containsKey('costCenters'), isFalse);
      expect(payload.containsKey('accountingBranches'), isFalse);
      final exportedCollections =
          chunks.map((chunk) => chunk['collection']).toList(growable: false);
      expect(exportedCollections, isNot(contains('costCenters')));
      expect(exportedCollections, isNot(contains('accountingBranches')));
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );

  test(
    'same-company client receives host cost center and accounting branch',
    () async {
      final host = await support.readyPhase5SqliteStore();
      await AccountingService.createSimpleMasterData(
        table: 'cost_centers',
        code: 'W03-CLIENT-CC',
        name: 'W03 client cost center',
      );
      await AccountingService.createSimpleMasterData(
        table: 'accounting_branches',
        code: 'W03-CLIENT-BR',
        name: 'W03 client branch',
      );
      final hostDeviceId = host.runtime.identity.deviceId;
      final chunks = await host.sync.exportSnapshotChunks(kind: 'full_store');
      final hostSnapshotJson = jsonEncode(<String, Object?>{
        'snapshotChunks': chunks,
      });

      await support.shutdownPhase5SqliteStoreForTesting();
      final client = await support.readyPhase5SqliteStore();
      await client.security.recoverOnlineStoreOwnerIdentity(
        storeId: 'ST-PHASE5',
        branchId: 'BR-PHASE5',
        storeName: 'Phase 5 Store',
        username: 'owner',
        password: 'OwnerPass123',
        hostDeviceId: hostDeviceId,
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.localOnly,
      );
      await client.sync.importSnapshotJson(hostSnapshotJson);

      final collections =
          chunks.map((chunk) => chunk['collection']).toList(growable: false);
      expect(collections, contains('costCenters'));
      expect(collections, contains('accountingBranches'));
      final clientDatabase = SqliteMigrationManager.database!;
      final clientRows = await clientDatabase.customSelect(
        '''
        SELECT 'cost_center' AS kind, code, name FROM cost_centers
        WHERE code = 'W03-CLIENT-CC'
        UNION ALL
        SELECT 'branch' AS kind, code, name FROM accounting_branches
        WHERE code = 'W03-CLIENT-BR'
        ORDER BY kind
        ''',
      ).get();
      expect(clientRows, hasLength(2));
      expect(clientRows.first.data['code'], 'W03-CLIENT-BR');
      expect(clientRows.last.data['code'], 'W03-CLIENT-CC');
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
}
