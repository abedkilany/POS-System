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
    'general ledger reads the persisted account journal line for its period',
    () async {
      const referenceId = 'm01-w1-general-ledger-physical-read';
      final from = DateTime.utc(2041, 6, 7);
      final to = DateTime.utc(2041, 6, 7, 23, 59, 59);
      final cashId = await AccountingService.resolveAccountRole('cash');
      final revenueId =
          await AccountingService.resolveAccountRole('sales_revenue');
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: from.add(const Duration(hours: 9)),
          referenceType: 'm01_w1_report_fixture',
          referenceId: referenceId,
          referenceNo: referenceId,
          description: 'M01 W1 general-ledger physical-read fixture',
          lines: <JournalLineDraft>[
            JournalLineDraft(accountId: cashId, debit: 58.75, credit: 0),
            JournalLineDraft(accountId: revenueId, debit: 0, credit: 58.75),
          ],
        ),
      );

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT je.id, je.status, jl.account_id, jl.debit, jl.credit '
        'FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id '
        "WHERE je.reference_type = 'm01_w1_report_fixture' "
        'AND je.reference_id = ? AND jl.account_id = ? '
        'AND je.deleted_at = \'\'',
        variables: <Variable<Object>>[
          Variable<String>(referenceId),
          Variable<String>(cashId),
        ],
      ).get();
      expect(persisted, hasLength(1));
      expect(persisted.single.read<String>('status'), 'posted');
      expect(persisted.single.read<double>('debit'), 58.75);
      expect(persisted.single.read<double>('credit'), 0);

      final report = await AccountingService.generalLedgerReport(
        accountId: cashId,
        from: from,
        to: to,
      );
      expect(report, hasLength(1));
      expect(report.single.accountId, cashId);
      expect(report.single.totalDebit, 58.75);
      expect(report.single.totalCredit, 0);
      expect(report.single.lines, hasLength(1));
      expect(report.single.lines.single.referenceId, referenceId);
      expect(report.single.lines.single.debit, 58.75);
      expect(report.single.lines.single.credit, 0);
    },
  );
}
