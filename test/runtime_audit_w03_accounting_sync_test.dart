import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/snapshot/unified_snapshot.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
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
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2037, 10, 2),
        description: 'W03 snapshot manual journal',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 26, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 26),
        ],
      );
      final database = SqliteMigrationManager.database!;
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
    },
    timeout: const Timeout(Duration(minutes: 3)),
  );
}
