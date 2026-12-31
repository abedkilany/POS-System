import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';

final _postingDate = DateTime.utc(2037, 4, 9, 12);

Future<void> _post(String description, double amount) =>
    AccountingService.createManualJournalEntry(
      entryDate: _postingDate,
      description: description,
      createdBy: 'm01-journal-actor',
      lines: [
        JournalLineDraft(
          accountId: 'acc_rent_expense',
          debit: amount,
          credit: 0,
        ),
        JournalLineDraft(accountId: 'acc_owner_capital', debit: 0, credit: amount),
      ],
    );

Future<List<List<Object?>>> _trialBalance() async {
  final rows = await AccountingService.trialBalanceReport(
    from: DateTime.utc(2037, 4, 1),
    to: DateTime.utc(2037, 4, 30),
  );
  return [
    for (final row in rows)
      if (row.accountId == 'acc_owner_capital' || row.accountId == 'acc_rent_expense')
        [row.accountId, row.debit, row.credit],
  ];
}

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
  });

  tearDown(() async {
    AccountingService.setMutationListener(null);
    await SqliteMigrationManager.resetForTesting();
  });

  test(
    'manual journal rolls back its entry and first line when the second line fails',
    () async {
      final before = await _trialBalance();
      var mutations = 0;
      AccountingService.setMutationListener(() => mutations++);

      Future<Map<String, Object?>> footprint() async {
        final row = await database.customSelect('''
          SELECT
            (SELECT COUNT(*) FROM journal_entries) AS entries,
            (SELECT COUNT(*) FROM journal_lines) AS lines,
            (SELECT COUNT(*) FROM accounting_audit_log WHERE action = 'post_entry') AS audit
        ''').getSingle();
        return row.data;
      }

      final durableBefore = await footprint();
      await database.customStatement('''
        CREATE TEMP TRIGGER m01_reject_journal_second_line
        BEFORE INSERT ON journal_lines
        WHEN NEW.line_no = 2 AND EXISTS (
          SELECT 1 FROM journal_entries
          WHERE id = NEW.entry_id AND description = 'M01 fault probe'
        )
        BEGIN
          SELECT RAISE(ABORT, 'M01 second-line write fault');
        END
      ''');

      await expectLater(
        _post('M01 fault probe', 37.50),
        throwsA(predicate<Object>(
          (error) => error.toString().contains('M01 second-line write fault'),
          'the injected fault after the entry and first line were inserted',
        )),
      );
      expect(await footprint(), durableBefore);
      expect(await _trialBalance(), before);
      expect(mutations, 0);

      await database.customStatement(
        'DROP TRIGGER m01_reject_journal_second_line',
      );
      await _post('M01 fault probe', 37.50);
      final posted = await database.customSelect('''
        SELECT entries.status, lines.account_id, lines.debit, lines.credit
        FROM journal_entries AS entries
        JOIN journal_lines AS lines ON entries.id = lines.entry_id
        WHERE entries.description = 'M01 fault probe'
        ORDER BY lines.line_no
      ''').get();
      expect(posted.map((row) => row.data.values.toList()), [
        ['posted', 'acc_rent_expense', 37.50, 0],
        ['posted', 'acc_owner_capital', 0, 37.50],
      ]);
      final recovered = await footprint();
      expect(recovered['entries'], (durableBefore['entries'] as int) + 1);
      expect(recovered['lines'], (durableBefore['lines'] as int) + 2);
      expect(recovered['audit'], (durableBefore['audit'] as int) + 1);
      expect(mutations, 1);
      expect(
        await _trialBalance(),
        unorderedEquals([
          ['acc_rent_expense', 37.50, 0],
          ['acc_owner_capital', 0, 37.50],
        ]),
      );
    },
  );

  test(
    'overlapping manual journals retain separate identities and exact per-entry sides',
    () async {
      await Future.wait<void>([
        _post('M01 concurrent A', 19.25),
        _post('M01 concurrent B', 48.75),
      ]);

      final entries = await database.customSelect('''
        SELECT id, reference_id, description, status, created_by
        FROM journal_entries
        WHERE description IN ('M01 concurrent A', 'M01 concurrent B')
        ORDER BY description
      ''').get();
      expect(entries, hasLength(2));
      expect(entries.map((row) => row.data['description']), [
        'M01 concurrent A',
        'M01 concurrent B',
      ]);
      expect(entries.map((row) => row.data['reference_id']).toSet(), hasLength(2));
      expect(entries.map((row) => row.data['status']), ['posted', 'posted']);
      expect(entries.map((row) => row.data['created_by']), [
        'm01-journal-actor',
        'm01-journal-actor',
      ]);

      final lines = await database.customSelect('''
        SELECT entries.description, lines.account_id, lines.debit, lines.credit
        FROM journal_entries AS entries
        JOIN journal_lines AS lines ON entries.id = lines.entry_id
        WHERE entries.description IN ('M01 concurrent A', 'M01 concurrent B')
        ORDER BY entries.description, lines.line_no
      ''').get();
      expect(lines.map((row) => row.data.values.toList()), [
        ['M01 concurrent A', 'acc_rent_expense', 19.25, 0],
        ['M01 concurrent A', 'acc_owner_capital', 0, 19.25],
        ['M01 concurrent B', 'acc_rent_expense', 48.75, 0],
        ['M01 concurrent B', 'acc_owner_capital', 0, 48.75],
      ]);
      expect(
        await _trialBalance(),
        unorderedEquals([
          ['acc_rent_expense', 68, 0],
          ['acc_owner_capital', 0, 68],
        ]),
      );
    },
  );
}
