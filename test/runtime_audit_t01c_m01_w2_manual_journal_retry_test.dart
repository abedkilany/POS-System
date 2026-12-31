import 'package:drift/drift.dart' hide isNotNull;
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

  tearDown(() async {
    await SqliteMigrationManager.resetForTesting();
    await database.close();
  });

  test(
    'AUD-T01C-M01-W2-ACC007-RETRY same edit token replay rejects without writes',
    () async {
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2037, 9, 8),
        description: 'M01 W2 retry source journal',
        createdBy: 'M01 W2 retry actor',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 31, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 31),
        ],
      );
      final source = await database.customSelect(
        '''
        SELECT id, reference_id FROM journal_entries
        WHERE reference_type = 'manual_journal'
          AND description = 'M01 W2 retry source journal'
          AND deleted_at = '' AND status = 'posted'
        ''',
      ).getSingle();
      final activeEntryId = source.read<String>('id');
      final baseReferenceId = source.read<String>('reference_id');
      final replacementDate = DateTime.utc(2037, 9, 9);
      const replacementDescription = 'M01 W2 replayed replacement journal';
      const replacementLines = <JournalLineDraft>[
        JournalLineDraft(accountId: 'acc_rent_expense', debit: 47, credit: 0),
        JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 47),
      ];

      Future<String> submitSameIntent() =>
          AccountingService.editManualJournalEntry(
            activeEntryId: activeEntryId,
            entryDate: replacementDate,
            description: replacementDescription,
            createdBy: 'M01 W2 retry actor',
            lines: replacementLines,
          );

      final replacementId = await submitSameIntent();
      expect(replacementId, isNotEmpty);
      final entriesBeforeReplay = await database.customSelect(
        'SELECT * FROM journal_entries ORDER BY id',
      ).get();
      final linesBeforeReplay = await database.customSelect(
        'SELECT * FROM journal_lines ORDER BY id',
      ).get();
      final auditBeforeReplay = await database.customSelect(
        'SELECT * FROM accounting_audit_log ORDER BY id',
      ).get();

      await expectLater(
        submitSameIntent(),
        throwsA(
          isA<StateError>().having(
            (error) => error.message,
            'message',
            'Only an active posted manual journal can be edited.',
          ),
        ),
      );

      final entriesAfterReplay = await database.customSelect(
        'SELECT * FROM journal_entries ORDER BY id',
      ).get();
      final linesAfterReplay = await database.customSelect(
        'SELECT * FROM journal_lines ORDER BY id',
      ).get();
      final auditAfterReplay = await database.customSelect(
        'SELECT * FROM accounting_audit_log ORDER BY id',
      ).get();
      expect(
        entriesAfterReplay.map((row) => row.data),
        entriesBeforeReplay.map((row) => row.data),
      );
      expect(
        linesAfterReplay.map((row) => row.data),
        linesBeforeReplay.map((row) => row.data),
      );
      expect(
        auditAfterReplay.map((row) => row.data),
        auditBeforeReplay.map((row) => row.data),
      );

      final activeFamily = await database.customSelect(
        '''
        SELECT id, reference_id, status, reversed_entry_id
        FROM journal_entries
        WHERE reference_type = 'manual_journal'
          AND (reference_id = ? OR instr(reference_id, ?) = 1)
          AND deleted_at = ''
        ORDER BY reference_id
        ''',
        variables: <Variable<Object>>[
          Variable<String>(baseReferenceId),
          Variable<String>('$baseReferenceId:manual_edit:'),
        ],
      ).get();
      expect(activeFamily, hasLength(2));
      final originalState = await database.customSelect(
        'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(activeEntryId)],
      ).getSingle();
      expect(originalState.read<String>('status'), 'reversed');
      expect(originalState.read<String>('reversed_by_entry_id'), isNotEmpty);
      final reversalCount = await database.customSelect(
        '''
        SELECT COUNT(*) AS count FROM journal_entries
        WHERE reference_type = 'manual_journal_reversal'
          AND reversed_entry_id = ? AND deleted_at = '' AND status = 'posted'
        ''',
        variables: <Variable<Object>>[Variable<String>(activeEntryId)],
      ).getSingle();
      expect((reversalCount.read<num>('count')).toInt(), 1);
      expect(
        activeFamily.where(
          (row) => row.read<String>('id') == replacementId &&
              row.read<String>('status') == 'posted',
        ),
        hasLength(1),
      );
    },
  );
}
