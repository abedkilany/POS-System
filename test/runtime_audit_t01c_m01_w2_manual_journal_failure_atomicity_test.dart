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
    AccountingService.setMutationListener(null);
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
  });

  tearDown(() async {
    AccountingService.setMutationListener(null);
    await SqliteMigrationManager.resetForTesting();
    await database.close();
  });

  // AUD-T01C-M01-W2-ACC007-FAILURE_ATOMICITY
  test(
    'late replacement journal insert failure rolls back prior reversal and audit',
    () async {
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2037, 6, 7),
        description: 'M01 W2 atomic edit source',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 41, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 41),
        ],
      );
      final source = await database.customSelect(
        "SELECT id, reference_id FROM journal_entries "
        "WHERE reference_type = 'manual_journal' "
        "AND description = 'M01 W2 atomic edit source' AND deleted_at = ''",
      ).getSingle();
      final sourceId = source.read<String>('id');
      final sourceReference = source.read<String>('reference_id');
      final originalLines = await database.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines '
        'WHERE entry_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[Variable<String>(sourceId)],
      ).get();
      final auditBefore = await database.customSelect(
        'SELECT COUNT(*) AS n FROM accounting_audit_log',
      ).getSingle();
      var mutationNotifications = 0;
      AccountingService.setMutationListener(() => mutationNotifications++);

      // editManualJournalEntry first writes a reversal, then inserts this
      // replacement. Abort at the later replacement insert inside its txn.
      await database.customStatement('''
        CREATE TRIGGER reject_m01_w2_manual_journal_replacement
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'manual_journal'
          AND NEW.description = 'M01 W2 injected late replacement'
        BEGIN
          SELECT RAISE(ABORT, 'injected M01 W2 manual journal replacement failure');
        END
      ''');

      await expectLater(
        AccountingService.editManualJournalEntry(
          activeEntryId: sourceId,
          entryDate: DateTime.utc(2037, 6, 8),
          description: 'M01 W2 injected late replacement',
          lines: const <JournalLineDraft>[
            JournalLineDraft(accountId: 'acc_rent_expense', debit: 53, credit: 0),
            JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 53),
          ],
        ),
        throwsA(
          predicate<Object>(
            (error) => error.toString().contains(
              'injected M01 W2 manual journal replacement failure',
            ),
          ),
        ),
      );

      final sourceAfter = await database.customSelect(
        'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sourceId)],
      ).getSingle();
      expect(sourceAfter.read<String>('status'), 'posted');
      expect(sourceAfter.read<String>('reversed_by_entry_id'), '');
      final originalLinesAfter = await database.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines '
        'WHERE entry_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[Variable<String>(sourceId)],
      ).get();
      expect(originalLinesAfter, hasLength(originalLines.length));
      for (var index = 0; index < originalLines.length; index++) {
        expect(
          originalLinesAfter[index].read<String>('account_id'),
          originalLines[index].read<String>('account_id'),
        );
        expect(
          originalLinesAfter[index].read<num>('debit'),
          originalLines[index].read<num>('debit'),
        );
        expect(
          originalLinesAfter[index].read<num>('credit'),
          originalLines[index].read<num>('credit'),
        );
      }
      final familyRows = await database.customSelect(
        '''
        SELECT id FROM journal_entries
        WHERE (reference_type = 'manual_journal_reversal'
               AND reference_id = ?)
           OR (reference_type = 'manual_journal'
               AND instr(reference_id, ?) = 1 AND reference_id <> ?)
        ''',
        variables: <Variable<Object>>[
          Variable<String>(sourceReference),
          Variable<String>('$sourceReference:manual_edit:'),
          Variable<String>(sourceReference),
        ],
      ).get();
      expect(familyRows, isEmpty);
      final auditAfter = await database.customSelect(
        'SELECT COUNT(*) AS n FROM accounting_audit_log',
      ).getSingle();
      expect(auditAfter.read<int>('n'), auditBefore.read<int>('n'));
      expect(mutationNotifications, 0);
    },
  );
}
