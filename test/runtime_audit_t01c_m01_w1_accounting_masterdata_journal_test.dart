import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = VentioDriftDatabase(NativeDatabase.memory());
    await database.initializeFoundation();
    SqliteMigrationManager.useDatabaseForTesting(database);
  });

  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'created cost center and branch are consumed by the posted journal',
    () async {
      addTearDown(database.close);
      await AccountingService.createSimpleMasterData(
        table: 'cost_centers',
        code: 'W1-MD-CC',
        name: 'W1 Master Data Cost Center',
      );
      await AccountingService.createSimpleMasterData(
        table: 'accounting_branches',
        code: 'W1-MD-BR',
        name: 'W1 Master Data Branch',
      );
      final center = await database.customSelect(
        "SELECT id, code, name FROM cost_centers WHERE code = 'W1-MD-CC'",
      ).getSingle();
      final branch = await database.customSelect(
        "SELECT id, code, name FROM accounting_branches WHERE code = 'W1-MD-BR'",
      ).getSingle();
      final expense = await AccountingService.createAccount(
        code: 'W1MD01',
        name: 'W1 Master Data Journal Expense',
        type: 'expense',
        normalBalance: 'debit',
      );
      final payable = await AccountingService.createAccount(
        code: 'W1MD02',
        name: 'W1 Master Data Journal Payable',
        type: 'liability',
        normalBalance: 'credit',
      );
      final referenceId = 'w1-master-data-journal';
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.utc(2026, 6, 1),
          referenceType: 'w1_master_data_journal',
          referenceId: referenceId,
          referenceNo: referenceId,
          description: 'W1 cost center and branch consumer',
          branchId: branch.read<String>('id'),
          lines: <JournalLineDraft>[
            JournalLineDraft(
              accountId: expense.id,
              debit: 40,
              credit: 0,
              costCenterId: center.read<String>('id'),
            ),
            JournalLineDraft(
              accountId: payable.id,
              debit: 0,
              credit: 40,
              costCenterId: center.read<String>('id'),
            ),
          ],
        ),
      );

      final journal = await database.customSelect(
        'SELECT id, status, branch_id FROM journal_entries WHERE reference_id = ?',
        variables: <Variable<Object>>[Variable<String>(referenceId)],
      ).getSingle();
      expect(journal.read<String>('status'), 'posted');
      expect(journal.read<String>('branch_id'), branch.read<String>('id'));
      final lines = await database.customSelect(
        'SELECT account_id, debit, credit, cost_center_id FROM journal_lines '
        'WHERE entry_id = ? ORDER BY account_id',
        variables: <Variable<Object>>[Variable<String>(journal.read<String>('id'))],
      ).get();
      expect(lines, hasLength(2));
      expect(lines.map((row) => row.read<String>('cost_center_id')),
          everyElement(center.read<String>('id')));
      expect(
        lines.fold<double>(
          0,
          (sum, row) => sum + row.read<double>('debit'),
        ),
        40,
      );
      expect(
        lines.fold<double>(
          0,
          (sum, row) => sum + row.read<double>('credit'),
        ),
        40,
      );
    },
  );
}
