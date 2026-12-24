import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
  });

  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'general ledger retains the original and compensating reversal amounts',
    () async {
      addTearDown(database.close);
      const referenceType = 'm01_w1_gl_reversal_fixture';
      const referenceId = 'm01-w1-gl-reversal';
      final cash = await AccountingService.resolveAccountRole('cash');
      final revenue = await AccountingService.resolveAccountRole('sales_revenue');
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.utc(2041, 8, 12, 9),
          referenceType: referenceType,
          referenceId: referenceId,
          referenceNo: referenceId,
          description: 'M01 W1 general-ledger reversal fixture',
          lines: <JournalLineDraft>[
            JournalLineDraft(accountId: cash, debit: 37.25, credit: 0),
            JournalLineDraft(accountId: revenue, debit: 0, credit: 37.25),
          ],
        ),
      );
      final original = await database.customSelect(
        'SELECT id FROM journal_entries WHERE reference_type = ? AND reference_id = ?',
        variables: const <Variable<Object>>[
          Variable<String>(referenceType),
          Variable<String>(referenceId),
        ],
      ).getSingle();
      final originalId = original.read<String>('id');
      await AccountingService.reverseEntryForReference(
        referenceType: referenceType,
        referenceId: referenceId,
        reason: 'M01 W1 general-ledger reversal',
        createdBy: 'M01 W1 audit witness',
        adjustCashLocationBalance: false,
      );

      final journalRows = await database.customSelect(
        'SELECT id, reference_id, reversed_entry_id, status, deleted_at '
        'FROM journal_entries WHERE reference_type = ? AND reference_id = ? '
        'OR reversed_entry_id = ?',
        variables: <Variable<Object>>[
          const Variable<String>(referenceType),
          const Variable<String>(referenceId),
          Variable<String>(originalId),
        ],
      ).get();
      expect(journalRows, hasLength(2));
      final originalRows =
          journalRows.where((row) => row.read<String>('id') == originalId);
      expect(originalRows, hasLength(1));
      expect(originalRows.single.read<String>('status'), 'reversed');
      final reversalRows = journalRows
          .where((row) => row.read<String>('reversed_entry_id') == originalId);
      expect(reversalRows, hasLength(1));
      expect(reversalRows.single.read<String>('status'), 'posted');
      expect(reversalRows.single.read<String>('deleted_at'), isEmpty);

      final report = await AccountingService.generalLedgerReport(
        accountId: cash,
        from: DateTime.utc(2040, 1, 1),
        to: DateTime.utc(2042, 1, 1),
      );
      final matchingLines = report.single.lines
          .where((line) => line.referenceId == referenceId)
          .toList();
      expect(matchingLines, hasLength(2));
      expect(matchingLines.map((line) => line.debit), contains(37.25));
      expect(matchingLines.map((line) => line.credit), contains(37.25));
      final net = matchingLines.fold<double>(
        0,
        (balance, line) => balance + line.debit - line.credit,
      );
      expect(net, 0);
    },
  );
}
