import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';

const _expenseAccount = 'acc_rent_expense';
const _cashAccount = 'acc_cash';

Future<VentioDriftDatabase> _openDatabase() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

Future<String> _createPeriod(
  VentioDriftDatabase database, {
  required String name,
  required DateTime from,
  required DateTime to,
  required String branchId,
}) async {
  await AccountingService.createAccountingPeriod(
    name: name,
    startDate: from,
    endDate: to,
    storeId: branchId.isEmpty ? '' : 'store-$branchId',
    branchId: branchId,
    createdBy: 'r21-audit',
  );
  final row = await database.customSelect(
    'SELECT id FROM accounting_periods WHERE name = ?',
    variables: <Variable<Object>>[Variable<String>(name)],
  ).getSingle();
  return row.data['id'].toString();
}

Future<String> _postOriginalEntry(
  VentioDriftDatabase database, {
  required String referenceId,
  required DateTime entryDate,
  required String branchId,
}) async {
  await AccountingService.createPostedEntry(
    JournalEntryDraft(
      entryDate: entryDate,
      referenceType: 'audit_r21_original',
      referenceId: referenceId,
      referenceNo: referenceId,
      description: 'R21 reversal guard original journal',
      storeId: 'store-$branchId',
      branchId: branchId,
      lines: const <JournalLineDraft>[
        JournalLineDraft(
          accountId: _expenseAccount,
          debit: 80,
          credit: 0,
        ),
        JournalLineDraft(
          accountId: _cashAccount,
          debit: 0,
          credit: 80,
        ),
      ],
    ),
  );
  final row = await database.customSelect(
    '''
    SELECT id FROM journal_entries
    WHERE reference_type = 'audit_r21_original'
      AND reference_id = ? AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[Variable<String>(referenceId)],
  ).getSingle();
  return row.data['id'].toString();
}

Future<Map<String, Object?>> _readOriginal(
  VentioDriftDatabase database,
  String originalId,
) async {
  final row = await database.customSelect(
    '''
    SELECT status, reversed_by_entry_id
    FROM journal_entries WHERE id = ?
    ''',
    variables: <Variable<Object>>[Variable<String>(originalId)],
  ).getSingle();
  return row.data;
}

Future<int> _postedReversalCount(
  VentioDriftDatabase database,
  String referenceId,
) async {
  final row = await database.customSelect(
    '''
    SELECT COUNT(*) AS c
    FROM journal_entries
    WHERE reference_type = 'audit_r21_original_reversal'
      AND reference_id = ? AND status = 'posted' AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[Variable<String>(referenceId)],
  ).getSingle();
  return (row.data['c'] as num).toInt();
}

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = await _openDatabase();
  });

  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'generic journal reversal cannot bypass a closed global period',
    () async {
      final now = DateTime.now().toUtc();
      const referenceId = 'r21-global-closed';
      final originalId = await _postOriginalEntry(
        database,
        referenceId: referenceId,
        entryDate: now.subtract(const Duration(days: 30)),
        branchId: 'north',
      );
      final periodId = await _createPeriod(
        database,
        name: 'R21 closed global period',
        from: now.subtract(const Duration(days: 2)),
        to: now.add(const Duration(days: 2)),
        branchId: '',
      );
      await AccountingService.closeAccountingPeriod(
        periodId: periodId,
        closedBy: 'r21-audit',
      );

      await expectLater(
        AccountingService.reverseEntryForReference(
          referenceType: 'audit_r21_original',
          referenceId: referenceId,
          reason: 'R21 closed global period probe',
        ),
        throwsA(isA<StateError>()),
      );

      final original = await _readOriginal(database, originalId);
      expect(original['status'], 'posted');
      expect(original['reversed_by_entry_id'], '');
      expect(await _postedReversalCount(database, referenceId), 0);
    },
  );

  test(
    'generic journal reversal cannot bypass a closed branch period',
    () async {
      final now = DateTime.now().toUtc();
      const referenceId = 'r21-branch-closed';
      final originalId = await _postOriginalEntry(
        database,
        referenceId: referenceId,
        entryDate: now.subtract(const Duration(days: 30)),
        branchId: 'north',
      );
      final periodId = await _createPeriod(
        database,
        name: 'R21 closed north period',
        from: now.subtract(const Duration(days: 2)),
        to: now.add(const Duration(days: 2)),
        branchId: 'north',
      );
      await AccountingService.closeAccountingPeriod(
        periodId: periodId,
        closedBy: 'r21-audit',
      );

      await expectLater(
        AccountingService.reverseEntryForReference(
          referenceType: 'audit_r21_original',
          referenceId: referenceId,
          reason: 'R21 closed branch period probe',
        ),
        throwsA(isA<StateError>()),
      );

      final original = await _readOriginal(database, originalId);
      expect(original['status'], 'posted');
      expect(original['reversed_by_entry_id'], '');
      expect(await _postedReversalCount(database, referenceId), 0);
    },
  );

  test(
    'generic journal reversal succeeds when its posting date is open',
    () async {
      final now = DateTime.now().toUtc();
      final oldPeriod = await _createPeriod(
        database,
        name: 'R21 unrelated closed period',
        from: now.subtract(const Duration(days: 60)),
        to: now.subtract(const Duration(days: 59)),
        branchId: 'north',
      );
      await AccountingService.closeAccountingPeriod(
        periodId: oldPeriod,
        closedBy: 'r21-audit',
      );
      const referenceId = 'r21-open-date';
      final originalId = await _postOriginalEntry(
        database,
        referenceId: referenceId,
        entryDate: now.subtract(const Duration(days: 7)),
        branchId: 'north',
      );

      await AccountingService.reverseEntryForReference(
        referenceType: 'audit_r21_original',
        referenceId: referenceId,
        reason: 'R21 open date control',
      );

      final original = await _readOriginal(database, originalId);
      expect(original['status'], 'reversed');
      expect(original['reversed_by_entry_id'], isNotEmpty);
      expect(await _postedReversalCount(database, referenceId), 1);
      final reversal = await database.customSelect(
        '''
        SELECT entry_date, posted_at, branch_id
        FROM journal_entries
        WHERE reversed_entry_id = ? AND status = 'posted'
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(originalId)],
      ).getSingle();
      expect(reversal.data['branch_id'], 'north');
      final reversalDate = DateTime.parse(
        reversal.data['entry_date'].toString(),
      );
      expect(
        reversalDate.isAfter(now.subtract(const Duration(minutes: 1))),
        isTrue,
      );
      expect(
        reversalDate.isBefore(now.add(const Duration(minutes: 1))),
        isTrue,
      );
    },
  );
}
