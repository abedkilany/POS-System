import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';

const _rentExpenseAccount = 'acc_rent_expense';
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
  required DateTime startDate,
  required DateTime endDate,
  required String branchId,
  required String storeId,
}) async {
  await AccountingService.createAccountingPeriod(
    name: name,
    startDate: startDate,
    endDate: endDate,
    branchId: branchId,
    storeId: storeId,
    createdBy: 'r19-audit',
  );
  final row = await database.customSelect(
    'SELECT id FROM accounting_periods WHERE name = ?',
    variables: <Variable<Object>>[Variable<String>(name)],
  ).getSingle();
  return row.data['id'].toString();
}

Future<String> _postBalancedJournal(
  VentioDriftDatabase database, {
  required String referenceId,
  required DateTime entryDate,
  required String branchId,
  required String storeId,
  double amount = 10,
  String debitAccountId = _rentExpenseAccount,
}) async {
  await AccountingService.createPostedEntry(
    JournalEntryDraft(
      entryDate: entryDate,
      referenceType: 'audit_r19',
      referenceId: referenceId,
      referenceNo: referenceId,
      description: 'R19 period close fixture',
      storeId: storeId,
      branchId: branchId,
      lines: <JournalLineDraft>[
        JournalLineDraft(
          accountId: debitAccountId,
          debit: amount,
          credit: 0,
          memo: 'R19 debit fixture',
        ),
        JournalLineDraft(
          accountId: _cashAccount,
          debit: 0,
          credit: amount,
          memo: 'R19 credit fixture',
        ),
      ],
    ),
  );
  final row = await database.customSelect(
    '''
    SELECT id FROM journal_entries
    WHERE reference_type = 'audit_r19' AND reference_id = ?
      AND deleted_at = ''
    ''',
    variables: <Variable<Object>>[Variable<String>(referenceId)],
  ).getSingle();
  return row.data['id'].toString();
}

Future<void> _increaseJournalAmount(
  VentioDriftDatabase database, {
  required String entryId,
  required String accountId,
  required String column,
  required double amount,
}) async {
  final changed = await database.customUpdate(
    'UPDATE journal_lines SET $column = $column + ? '
    'WHERE entry_id = ? AND account_id = ?',
    variables: <Variable<Object>>[
      Variable<double>(amount),
      Variable<String>(entryId),
      Variable<String>(accountId),
    ],
  );
  expect(changed, 1);
}

Future<({double debit, double credit})> _journalTotals(
  VentioDriftDatabase database, {
  DateTime? from,
  DateTime? to,
  String? branchId,
}) async {
  final predicates = <String>[
    "je.status = 'posted'",
    "je.deleted_at = ''",
  ];
  final variables = <Variable<Object>>[];
  if (from != null) {
    predicates.add('datetime(je.entry_date) >= datetime(?)');
    variables.add(Variable<String>(from.toUtc().toIso8601String()));
  }
  if (to != null) {
    predicates.add('datetime(je.entry_date) <= datetime(?)');
    variables.add(Variable<String>(to.toUtc().toIso8601String()));
  }
  if (branchId != null) {
    predicates.add('je.branch_id = ?');
    variables.add(Variable<String>(branchId));
  }
  final row = await database.customSelect(
    '''
    SELECT COALESCE(SUM(jl.debit), 0) AS debit,
           COALESCE(SUM(jl.credit), 0) AS credit
    FROM journal_entries je
    INNER JOIN journal_lines jl ON jl.entry_id = je.id
    WHERE ${predicates.join(' AND ')}
    ''',
    variables: variables,
  ).getSingle();
  return (
    debit: (row.data['debit'] as num).toDouble(),
    credit: (row.data['credit'] as num).toDouble(),
  );
}

Future<Map<String, Object?>> _periodRow(
  VentioDriftDatabase database,
  String periodId,
) async {
  final row = await database.customSelect(
    'SELECT status, closed_at, closed_by FROM accounting_periods WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(periodId)],
  ).getSingle();
  return row.data;
}

Future<int> _closeAuditCount(
  VentioDriftDatabase database,
  String periodId,
) async {
  final row = await database.customSelect(
    '''
    SELECT COUNT(*) AS c
    FROM accounting_audit_log
    WHERE action = 'close_period'
      AND entity_type = 'accounting_period' AND entity_id = ?
    ''',
    variables: <Variable<Object>>[Variable<String>(periodId)],
  ).getSingle();
  return (row.data['c'] as num).toInt();
}

Future<Object?> _capture(Future<Object?> Function() operation) async {
  try {
    return await operation();
  } catch (error) {
    return error;
  }
}

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = await _openDatabase();
  });

  tearDown(SqliteMigrationManager.resetForTesting);

  test(
    'period close ignores unbalanced journals outside its date and branch scope',
    () async {
      final from = DateTime.utc(2026, 1, 1);
      final to = DateTime.utc(2026, 1, 31, 23, 59, 59);
      final periodId = await _createPeriod(
        database,
        name: 'R19 scoped close pass',
        startDate: from,
        endDate: to,
        branchId: 'north',
        storeId: 'store-north',
      );
      await _postBalancedJournal(
        database,
        referenceId: 'r19-scope-pass-in-period',
        entryDate: DateTime.utc(2026, 1, 15),
        branchId: 'north',
        storeId: 'store-north',
      );
      final outsideDateId = await _postBalancedJournal(
        database,
        referenceId: 'r19-scope-pass-outside-date',
        entryDate: DateTime.utc(2026, 2, 15),
        branchId: 'north',
        storeId: 'store-north',
      );
      await _increaseJournalAmount(
        database,
        entryId: outsideDateId,
        accountId: _rentExpenseAccount,
        column: 'debit',
        amount: 5,
      );
      final outsideBranchId = await _postBalancedJournal(
        database,
        referenceId: 'r19-scope-pass-outside-branch',
        entryDate: DateTime.utc(2026, 1, 16),
        branchId: 'south',
        storeId: 'store-south',
      );
      await _increaseJournalAmount(
        database,
        entryId: outsideBranchId,
        accountId: _cashAccount,
        column: 'credit',
        amount: 7,
      );

      final scopedTotals = await _journalTotals(
        database,
        from: from,
        to: to,
        branchId: 'north',
      );
      final globalTotals = await _journalTotals(database);
      expect(scopedTotals.debit, 10);
      expect(scopedTotals.credit, 10);
      expect(globalTotals.debit, 35);
      expect(globalTotals.credit, 37);

      await AccountingService.closeAccountingPeriod(
        periodId: periodId,
        closedBy: 'r19-audit',
      );

      final period = await _periodRow(database, periodId);
      expect(period['status'], 'closed');
      expect(period['closed_by'], 'r19-audit');
      expect(await _closeAuditCount(database, periodId), 1);
    },
  );

  test(
    'period close rejects a scoped imbalance hidden by an opposite branch imbalance',
    () async {
      final from = DateTime.utc(2026, 3, 1);
      final to = DateTime.utc(2026, 3, 31, 23, 59, 59);
      final periodId = await _createPeriod(
        database,
        name: 'R19 scoped imbalance',
        startDate: from,
        endDate: to,
        branchId: 'north',
        storeId: 'store-north',
      );
      final inScopeId = await _postBalancedJournal(
        database,
        referenceId: 'r19-scoped-imbalance-north',
        entryDate: DateTime.utc(2026, 3, 12),
        branchId: 'north',
        storeId: 'store-north',
      );
      await _increaseJournalAmount(
        database,
        entryId: inScopeId,
        accountId: _rentExpenseAccount,
        column: 'debit',
        amount: 5,
      );
      final outsideBranchId = await _postBalancedJournal(
        database,
        referenceId: 'r19-scoped-imbalance-south',
        entryDate: DateTime.utc(2026, 3, 13),
        branchId: 'south',
        storeId: 'store-south',
      );
      await _increaseJournalAmount(
        database,
        entryId: outsideBranchId,
        accountId: _cashAccount,
        column: 'credit',
        amount: 5,
      );

      final scopedTotals = await _journalTotals(
        database,
        from: from,
        to: to,
        branchId: 'north',
      );
      final globalTotals = await _journalTotals(database);
      expect(scopedTotals.debit, 15);
      expect(scopedTotals.credit, 10);
      expect(globalTotals.debit, 25);
      expect(globalTotals.credit, 25);

      await expectLater(
        AccountingService.closeAccountingPeriod(
          periodId: periodId,
          closedBy: 'r19-audit',
        ),
        throwsA(isA<StateError>()),
      );

      final period = await _periodRow(database, periodId);
      expect(period['status'], 'open');
      expect(period['closed_at'], isNull);
      expect(await _closeAuditCount(database, periodId), 0);
    },
  );

  test(
    'concurrent close and in-period posting have a serializable outcome',
    () async {
      for (var index = 0; index < 8; index++) {
        final day = index + 1;
        final date = DateTime.utc(2042, 1, day);
        final from = DateTime.utc(2042, 1, day);
        final to = DateTime.utc(2042, 1, day, 23, 59, 59);
        final periodId = await _createPeriod(
          database,
          name: 'R19 posting race $day',
          startDate: from,
          endDate: to,
          branchId: 'north',
          storeId: 'store-north',
        );
        final outcomes = await Future.wait<Object?>(<Future<Object?>>[
          _capture(() async {
            await AccountingService.closeAccountingPeriod(
              periodId: periodId,
              closedBy: 'r19-audit',
            );
            return null;
          }),
          _capture(
            () => AccountingService.createPostedEntry(
              JournalEntryDraft(
                entryDate: date,
                referenceType: 'audit_r19_race',
                referenceId: 'r19-post-close-race-$day',
                referenceNo: 'r19-post-close-race-$day',
                description: 'R19 close and posting race fixture',
                storeId: 'store-north',
                branchId: 'north',
                lines: const <JournalLineDraft>[
                  JournalLineDraft(
                    accountId: _rentExpenseAccount,
                    debit: 4,
                    credit: 0,
                  ),
                  JournalLineDraft(
                    accountId: _cashAccount,
                    debit: 0,
                    credit: 4,
                  ),
                ],
              ),
            ),
          ),
        ]);

        expect(outcomes.first, isNull);
        final postedResult = outcomes.last;
        final period = await _periodRow(database, periodId);
        expect(period['status'], 'closed');
        if (postedResult is String) {
          expect(postedResult, isNotEmpty);
          final entry = await database.customSelect(
            '''
            SELECT posted_at FROM journal_entries
            WHERE id = ? AND status = 'posted' AND deleted_at = ''
            ''',
            variables: <Variable<Object>>[
              Variable<String>(postedResult),
            ],
          ).getSingleOrNull();
          expect(entry, isNotNull);
          final postedAt = DateTime.parse(entry!.data['posted_at'].toString());
          final closedAt = DateTime.parse(period['closed_at'].toString());
          expect(
            postedAt.isAfter(closedAt),
            isFalse,
            reason: 'A post accepted after period closure is not serializable.',
          );
        } else {
          expect(postedResult, isA<StateError>());
          final row = await database.customSelect(
            '''
            SELECT COUNT(*) AS c FROM journal_entries
            WHERE reference_type = 'audit_r19_race'
              AND reference_id = ? AND deleted_at = ''
            ''',
            variables: <Variable<Object>>[
              Variable<String>('r19-post-close-race-$day'),
            ],
          ).getSingle();
          expect((row.data['c'] as num).toInt(), 0);
        }
      }
    },
  );

  test(
    'closing a period retains balance from a deactivated account history',
    () async {
      final from = DateTime.utc(2037, 4, 1);
      final to = DateTime.utc(2037, 4, 30, 23, 59, 59);
      final periodId = await _createPeriod(
        database,
        name: 'R19 inactive-account close',
        startDate: from,
        endDate: to,
        branchId: 'north',
        storeId: 'store-north',
      );
      final expense = await AccountingService.createAccount(
        code: '9975',
        name: 'R19 inactive historical expense',
        type: 'expense',
        normalBalance: 'debit',
        subtype: 'operating_expense',
      );
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.utc(2037, 4, 12),
          referenceType: 'audit_r19_inactive',
          referenceId: 'r19-inactive-period-history',
          description: 'R19 inactive account period history',
          storeId: 'store-north',
          branchId: 'north',
          lines: <JournalLineDraft>[
            JournalLineDraft(
              accountId: expense.id,
              debit: 25,
              credit: 0,
            ),
            const JournalLineDraft(
              accountId: _cashAccount,
              debit: 0,
              credit: 25,
            ),
          ],
        ),
      );
      await AccountingService.setAccountActive(
        accountId: expense.id,
        active: false,
      );

      await AccountingService.closeAccountingPeriod(
        periodId: periodId,
        closedBy: 'r19-audit',
      );

      final period = await _periodRow(database, periodId);
      expect(period['status'], 'closed');
      final scopedTrialBalance = await AccountingService.trialBalanceReport(
        from: from,
        to: to,
      );
      final historicalExpense = scopedTrialBalance.singleWhere(
        (row) => row.accountId == expense.id,
      );
      final cash = scopedTrialBalance.singleWhere(
        (row) => row.accountId == _cashAccount,
      );
      expect(historicalExpense.debit, 25);
      expect(cash.credit, 25);
    },
  );

  test(
    'period status remains open when writing its close audit record fails',
    () async {
      final periodId = await _createPeriod(
        database,
        name: 'R19 close audit atomicity',
        startDate: DateTime.utc(2043, 1, 1),
        endDate: DateTime.utc(2043, 1, 31, 23, 59, 59),
        branchId: 'north',
        storeId: 'store-north',
      );
      await database.customStatement('''
        CREATE TRIGGER r19_reject_close_audit
        BEFORE INSERT ON accounting_audit_log
        WHEN NEW.action = 'close_period'
        BEGIN
          SELECT RAISE(ABORT, 'R19 injected close audit failure');
        END
        ''');

      Object? closeError;
      try {
        await AccountingService.closeAccountingPeriod(
          periodId: periodId,
          closedBy: 'r19-audit',
        );
      } catch (error) {
        closeError = error;
      }

      expect(closeError, isNotNull);
      final period = await _periodRow(database, periodId);
      expect(period['status'], 'open');
      expect(period['closed_at'], isNull);
      expect(await _closeAuditCount(database, periodId), 0);
    },
  );
}
