import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/journal_entry.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  setUp(() async {
    await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'trial balance reads the persisted period journal entry and its lines',
    () async {
      const referenceId = 'm01-w1-trial-balance-physical-read';
      final from = DateTime.utc(2041, 4, 12);
      final to = DateTime.utc(2041, 4, 12, 23, 59, 59);
      final cashId = await AccountingService.resolveAccountRole('cash');
      final revenueId =
          await AccountingService.resolveAccountRole('sales_revenue');
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: from.add(const Duration(hours: 8)),
          referenceType: 'm01_w1_report_fixture',
          referenceId: referenceId,
          referenceNo: referenceId,
          description: 'M01 W1 trial-balance physical-read fixture',
          lines: <JournalLineDraft>[
            JournalLineDraft(accountId: cashId, debit: 41.25, credit: 0),
            JournalLineDraft(accountId: revenueId, debit: 0, credit: 41.25),
          ],
        ),
      );

      final db = SqliteMigrationManager.database!;
      final persisted = await db.customSelect(
        'SELECT je.id, je.status, jl.account_id, jl.debit, jl.credit '
        'FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id '
        "WHERE je.reference_type = 'm01_w1_report_fixture' "
        'AND je.reference_id = ? AND je.deleted_at = \'\' '
        'ORDER BY jl.account_id',
        variables: <Variable<Object>>[Variable<String>(referenceId)],
      ).get();
      expect(persisted, hasLength(2));
      expect(persisted.map((row) => row.read<String>('status')).toSet(),
          <String>{'posted'});
      final persistedCash =
          persisted.singleWhere((row) => row.read<String>('account_id') == cashId);
      final persistedRevenue = persisted
          .singleWhere((row) => row.read<String>('account_id') == revenueId);
      expect(persistedCash.read<double>('debit'), 41.25);
      expect(persistedCash.read<double>('credit'), 0);
      expect(persistedRevenue.read<double>('debit'), 0);
      expect(persistedRevenue.read<double>('credit'), 41.25);

      final report = await AccountingService.trialBalanceReport(
        from: from,
        to: to,
      );
      final reportCash = report.singleWhere((row) => row.accountId == cashId);
      final reportRevenue =
          report.singleWhere((row) => row.accountId == revenueId);
      expect(reportCash.debit, 41.25);
      expect(reportCash.credit, 0);
      expect(reportRevenue.debit, 0);
      expect(reportRevenue.credit, 41.25);
      expect(report.fold<double>((sum, row) => sum + row.debit, 0), 41.25);
      expect(report.fold<double>((sum, row) => sum + row.credit, 0), 41.25);
    },
  );

  test(
    'trial balance reversed date interval has no period movement and keeps opening balances',
    () async {
      const referenceId = 'm01-w1-trial-balance-invalid-range';
      final postedAt = DateTime.utc(2041, 5, 12, 8);
      final cashId = await AccountingService.resolveAccountRole('cash');
      final revenueId =
          await AccountingService.resolveAccountRole('sales_revenue');
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: postedAt,
          referenceType: 'm01_w1_report_fixture',
          referenceId: referenceId,
          referenceNo: referenceId,
          description: 'M01 W1 reversed-range trial-balance fixture',
          lines: <JournalLineDraft>[
            JournalLineDraft(accountId: cashId, debit: 26, credit: 0),
            JournalLineDraft(accountId: revenueId, debit: 0, credit: 26),
          ],
        ),
      );

      final report = await AccountingService.trialBalanceReport(
        from: DateTime.utc(2041, 5, 13),
        to: DateTime.utc(2041, 5, 11, 23, 59, 59),
      );
      final reportCash = report.singleWhere((row) => row.accountId == cashId);
      final reportRevenue =
          report.singleWhere((row) => row.accountId == revenueId);
      expect(reportCash.debit, 0);
      expect(reportCash.credit, 0);
      expect(reportCash.opening, 26);
      expect(reportCash.closing, 26);
      expect(reportRevenue.debit, 0);
      expect(reportRevenue.credit, 0);
      expect(reportRevenue.opening, 26);
      expect(reportRevenue.closing, 26);
      expect(
        report
            .where((row) => row.debit != 0 || row.credit != 0),
        isEmpty,
      );
    },
  );

}
