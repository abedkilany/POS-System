import 'dart:io';

import 'package:drift/drift.dart';
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/accounting/accounting_account_role.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/ventio_drift_database.dart';
import 'package:ventio/models/journal_entry.dart';
import 'support/test_business_session_context.dart';

Future<VentioDriftDatabase> _openW03Database() async {
  final database = VentioDriftDatabase(NativeDatabase.memory());
  await database.initializeFoundation();
  SqliteMigrationManager.useDatabaseForTesting(database);
  return database;
}

Future<int> _count(VentioDriftDatabase database, String table,
    {String where = ''}) async {
  final row = await database.customSelect(
    'SELECT COUNT(*) AS n FROM $table $where',
  ).getSingle();
  return (row.data['n'] as num).toInt();
}

void main() {
  late VentioDriftDatabase database;

  setUp(() async {
    database = await _openW03Database();
  });

  tearDown(() async {
    await SqliteMigrationManager.resetForTesting();
    await database.close();
  });

  test(
    'account creation validates before writing and normalizes accepted data',
    () async {
      final accountCountBefore = await _count(
        database,
        'accounts',
        where: "WHERE code = 'W03-NEW'",
      );
      expect(accountCountBefore, 0);

      await expectLater(
        AccountingService.createAccount(
          code: '   ',
          name: 'No code',
          type: 'expense',
          normalBalance: 'debit',
        ),
        throwsA(isA<ArgumentError>()),
      );
      await expectLater(
        AccountingService.createAccount(
          code: 'W03-BAD-TYPE',
          name: 'Unsupported type',
          type: 'not-a-ledger-type',
          normalBalance: 'debit',
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        await _count(
          database,
          'accounts',
          where: "WHERE code IN ('W03-BAD-TYPE')",
        ),
        0,
        reason: 'Rejected account drafts must leave no account row.',
      );

      final created = await AccountingService.createAccount(
        code: ' W03-NEW ',
        name: '  W03 independently observed account  ',
        type: ' EXPENSE ',
        normalBalance: ' DEBIT ',
        currency: ' usd ',
        description: '  durable description  ',
      );
      final stored = await database.customSelect(
        'SELECT code, name, type, normal_balance, currency, description '
        'FROM accounts WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(created.id)],
      ).getSingle();
      expect(stored.data['code'], 'W03-NEW');
      expect(stored.data['name'], 'W03 independently observed account');
      expect(stored.data['type'], 'expense');
      expect(stored.data['normal_balance'], 'debit');
      expect(stored.data['currency'], 'USD');
      expect(stored.data['description'], 'durable description');
      expect(
        await AccountingService.listAccounts(activeOnly: false)
            .then((rows) => rows.where((row) => row.id == created.id).length),
        1,
      );
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.utc(2037, 4, 1),
          referenceType: 'w03_created_account_post',
          referenceId: created.id,
          description: 'W03 created account is postable',
          lines: <JournalLineDraft>[
            JournalLineDraft(accountId: created.id, debit: 12, credit: 0),
            const JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 12),
          ],
        ),
      );
      final createdAccountPosting = await database.customSelect(
        '''
        SELECT account_id, debit, credit FROM journal_lines jl
        JOIN journal_entries je ON je.id = jl.entry_id
        WHERE je.reference_type = 'w03_created_account_post'
          AND je.reference_id = ? AND je.status = 'posted'
        ''',
        variables: <Variable<Object>>[Variable<String>(created.id)],
      ).get();
      expect(createdAccountPosting, hasLength(2));
      expect(createdAccountPosting.first.data['account_id'], created.id);
      expect((createdAccountPosting.first.data['debit'] as num).toDouble(), 12);
    },
  );

  test(
    'concurrent creates for one ledger code leave one durable account row',
    () async {
      Future<bool> attempt(String name) async {
        try {
          await AccountingService.createAccount(
            code: 'W03-RACE',
            name: name,
            type: 'expense',
            normalBalance: 'debit',
          );
          return true;
        } catch (_) {
          return false;
        }
      }

      final outcomes = await Future.wait<bool>(<Future<bool>>[
        attempt('W03 concurrent writer A'),
        attempt('W03 concurrent writer B'),
      ]);
      expect(outcomes.where((created) => created), hasLength(1));
      expect(outcomes.where((created) => !created), hasLength(1));
      expect(
        await _count(
          database,
          'accounts',
          where: "WHERE code = 'W03-RACE' AND deleted_at = ''",
        ),
        1,
      );
    },
  );

  test(
    'account edit rejects a duplicate code without partially changing its current row',
    () async {
      final target = await AccountingService.createAccount(
        code: 'W03-EDIT-A',
        name: 'W03 edit target',
        type: 'expense',
        normalBalance: 'debit',
      );
      final occupied = await AccountingService.createAccount(
        code: 'W03-EDIT-B',
        name: 'W03 occupied code',
        type: 'expense',
        normalBalance: 'debit',
      );
      await expectLater(
        AccountingService.updateAccount(
          accountId: target.id,
          code: occupied.code,
          name: 'Must not partially persist',
          type: 'expense',
          normalBalance: 'debit',
        ),
        throwsA(isA<StateError>()),
      );
      final saved = (await AccountingService.listAccounts(activeOnly: false))
          .singleWhere((row) => row.id == target.id);
      expect(saved.code, 'W03-EDIT-A');
      expect(saved.name, 'W03 edit target');
      expect(
        await _count(
          database,
          'accounts',
          where: "WHERE code = 'W03-EDIT-B' AND deleted_at = ''",
        ),
        1,
      );
    },
  );

  test(
    'concurrent edits of one account persist one complete requested value set',
    () async {
      final account = await AccountingService.createAccount(
        code: 'W03-EDIT-RACE',
        name: 'W03 race original',
        type: 'expense',
        normalBalance: 'debit',
      );
      final results = await Future.wait<bool>(<Future<bool>>[
        AccountingService.updateAccount(
          accountId: account.id,
          code: 'W03-EDIT-RACE-A',
          name: 'W03 race writer A',
          type: 'expense',
          normalBalance: 'debit',
          currency: 'usd',
        ).then((_) => true, onError: (_) => false),
        AccountingService.updateAccount(
          accountId: account.id,
          code: 'W03-EDIT-RACE-B',
          name: 'W03 race writer B',
          type: 'expense',
          normalBalance: 'debit',
          currency: 'eur',
        ).then((_) => true, onError: (_) => false),
      ]);
      expect(results, everyElement(isTrue));
      final saved = (await AccountingService.listAccounts(activeOnly: false))
          .singleWhere((row) => row.id == account.id);
      expect(
        (saved.code == 'W03-EDIT-RACE-A' &&
                saved.name == 'W03 race writer A' &&
                saved.currency == 'USD') ||
            (saved.code == 'W03-EDIT-RACE-B' &&
                saved.name == 'W03 race writer B' &&
                saved.currency == 'EUR'),
        isTrue,
      );
    },
  );

  test(
    'deactivating a ledger account prevents a cross-module journal post without side effects',
    () async {
      final account = await AccountingService.createAccount(
        code: 'W03-INACTIVE-POST',
        name: 'W03 account for cross-module guard',
        type: 'expense',
        normalBalance: 'debit',
      );
      Future<bool> deactivate() async {
        try {
          await AccountingService.setAccountActive(
            accountId: account.id,
            active: false,
          );
          return true;
        } catch (_) {
          return false;
        }
      }

      Future<bool> post() async {
        try {
          await AccountingService.createPostedEntry(
            JournalEntryDraft(
              entryDate: DateTime.utc(2037, 4, 6),
              referenceType: 'w03_inactive_account_attempt',
              referenceId: account.id,
              description: 'Concurrent deactivation posting fixture',
              lines: <JournalLineDraft>[
                JournalLineDraft(accountId: account.id, debit: 19, credit: 0),
                const JournalLineDraft(
                  accountId: 'acc_cash',
                  debit: 0,
                  credit: 19,
                ),
              ],
            ),
          );
          return true;
        } catch (_) {
          return false;
        }
      }

      final outcomes = await Future.wait<bool>(<Future<bool>>[
        deactivate(),
        post(),
      ]);
      final saved = (await AccountingService.listAccounts(activeOnly: false))
          .singleWhere((row) => row.id == account.id);
      final postedCount = await _count(
        database,
        'journal_entries',
        where: "WHERE reference_type = 'w03_inactive_account_attempt' "
            "AND status = 'posted' AND deleted_at = ''",
      );
      if (outcomes.first) {
        expect(saved.isActive, isFalse);
        expect(postedCount, 0);
      } else {
        expect(outcomes.last, isTrue);
        expect(saved.isActive, isTrue);
        expect(postedCount, 1);
      }
    },
  );

  test(
    'account activation persists and posted-history deletion is refused',
    () async {
      final account = await AccountingService.createAccount(
        code: 'W03-HISTORY',
        name: 'History protected expense',
        type: 'expense',
        normalBalance: 'debit',
      );
      await AccountingService.setAccountActive(
        accountId: account.id,
        active: false,
      );
      expect(
        (await AccountingService.listAccounts(activeOnly: false))
            .singleWhere((row) => row.id == account.id)
            .isActive,
        isFalse,
      );
      await AccountingService.setAccountActive(
        accountId: account.id,
        active: true,
      );
      await AccountingService.setAccountActive(
        accountId: account.id,
        active: true,
      );
      expect(
        (await AccountingService.listAccounts()).any((row) => row.id == account.id),
        isTrue,
      );

      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.utc(2037, 4, 5),
          referenceType: 'w03_account_use',
          referenceId: 'W03-HISTORY-POST',
          description: 'History-protection fixture',
          lines: <JournalLineDraft>[
            JournalLineDraft(accountId: account.id, debit: 27, credit: 0),
            const JournalLineDraft(
              accountId: 'acc_cash',
              debit: 0,
              credit: 27,
            ),
          ],
        ),
      );
      await expectLater(
        AccountingService.deleteAccount(account.id),
        throwsA(isA<StateError>()),
      );
      expect(
        (await AccountingService.listAccounts(activeOnly: false))
            .singleWhere((row) => row.id == account.id)
            .isActive,
        isTrue,
        reason: 'A rejected deletion must preserve the historical account.',
      );
      expect(
        await _count(
          database,
          'accounts',
          where: "WHERE id = '${account.id}' AND deleted_at = ''",
        ),
        1,
      );
      final unused = await AccountingService.createAccount(
        code: 'W03-DELETE-RETRY',
        name: 'W03 unused account',
        type: 'expense',
        normalBalance: 'debit',
      );
      await AccountingService.deleteAccount(unused.id);
      await expectLater(
        AccountingService.deleteAccount(unused.id),
        throwsA(anything),
      );
      expect(
        await _count(
          database,
          'accounts',
          where: "WHERE id = '${unused.id}' AND deleted_at <> ''",
        ),
        1,
      );
      final racingDelete = await AccountingService.createAccount(
        code: 'W03-DELETE-RACE',
        name: 'W03 concurrent deletion',
        type: 'expense',
        normalBalance: 'debit',
      );
      await Future.wait<void>(<Future<void>>[
        AccountingService.deleteAccount(racingDelete.id),
        AccountingService.deleteAccount(racingDelete.id),
      ]);
      expect(
        await _count(
          database,
          'accounts',
          where: "WHERE id = '${racingDelete.id}' AND deleted_at <> ''",
        ),
        1,
      );
    },
  );

  test(
    'account deletion racing with a journal post leaves no posted row on a deleted account',
    () async {
      final account = await AccountingService.createAccount(
        code: 'W03-DELETE-POST-RACE',
        name: 'W03 deletion-posting race',
        type: 'expense',
        normalBalance: 'debit',
      );
      Future<bool> delete() async {
        try {
          await AccountingService.deleteAccount(account.id);
          return true;
        } catch (_) {
          return false;
        }
      }

      Future<bool> post() async {
        try {
          await AccountingService.createPostedEntry(
            JournalEntryDraft(
              entryDate: DateTime.utc(2037, 4, 7),
              referenceType: 'w03_delete_post_race',
              referenceId: account.id,
              description: 'W03 delete/post race',
              lines: <JournalLineDraft>[
                JournalLineDraft(accountId: account.id, debit: 21, credit: 0),
                const JournalLineDraft(
                  accountId: 'acc_cash',
                  debit: 0,
                  credit: 21,
                ),
              ],
            ),
          );
          return true;
        } catch (_) {
          return false;
        }
      }

      final results = await Future.wait<bool>(<Future<bool>>[delete(), post()]);
      final deleted = await _count(
        database,
        'accounts',
        where: "WHERE id = '${account.id}' AND deleted_at <> ''",
      );
      final posted = await _count(
        database,
        'journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id',
        where: "WHERE je.reference_type = 'w03_delete_post_race' "
            "AND jl.account_id = '${account.id}' "
            "AND je.status = 'posted' AND je.deleted_at = ''",
      );
      final accountState = await database.customSelect(
        'SELECT deleted_at FROM accounts WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(account.id)],
      ).getSingle();
      expect(results.any((result) => result), isTrue);
      if (deleted == 1) {
        expect(results.first, isTrue);
        expect(results.last, isFalse);
        expect(posted, 0);
        expect(accountState.data['deleted_at'], isNotEmpty);
      } else {
        expect(results.last, isTrue);
        expect(accountState.data['deleted_at'], '');
        expect(posted, 1);
      }
    },
  );

  test(
    'manual journal posts exact balanced lines and rejects an unbalanced draft atomically',
    () async {
      final before = await _count(
        database,
        'journal_entries',
        where: "WHERE reference_type = 'manual_journal' AND deleted_at = ''",
      );
      await expectLater(
        AccountingService.createManualJournalEntry(
          entryDate: DateTime.utc(2037, 5, 6),
          description: 'Rejected unbalanced draft',
          lines: const <JournalLineDraft>[
            JournalLineDraft(accountId: 'acc_rent_expense', debit: 30, credit: 0),
            JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 29),
          ],
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        await _count(
          database,
          'journal_entries',
          where: "WHERE reference_type = 'manual_journal' AND deleted_at = ''",
        ),
        before,
      );

      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2037, 5, 6),
        description: 'W03 balanced journal',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 30, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 30),
        ],
      );
      final totals = await database.customSelect(
        '''
        SELECT jl.account_id, SUM(jl.debit) AS debit, SUM(jl.credit) AS credit
        FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'manual_journal'
          AND je.description = 'W03 balanced journal' AND je.deleted_at = ''
        GROUP BY jl.account_id
        ORDER BY jl.account_id
        ''',
      ).get();
      expect(totals, hasLength(2));
      final expense = totals.singleWhere(
        (row) => row.data['account_id'] == 'acc_rent_expense',
      );
      final cash = totals.singleWhere(
        (row) => row.data['account_id'] == 'acc_cash',
      );
      expect((expense.data['debit'] as num).toDouble(), 30);
      expect((expense.data['credit'] as num).toDouble(), 0);
      expect((cash.data['debit'] as num).toDouble(), 0);
      expect((cash.data['credit'] as num).toDouble(), 30);
    },
  );

  test(
    'manual journal reversal posts exact opposite sides once when retried',
    () async {
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2037, 5, 16),
        description: 'W03 reversal source',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 84, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 84),
        ],
      );
      final original = await database.customSelect(
        '''
        SELECT id, reference_id FROM journal_entries
        WHERE reference_type = 'manual_journal'
          AND description = 'W03 reversal source' AND deleted_at = ''
        ''',
      ).getSingle();
      final originalId = original.data['id'].toString();
      final referenceId = original.data['reference_id'].toString();
      await AccountingService.reverseEntryForReference(
        referenceType: 'manual_journal',
        referenceId: referenceId,
        reason: 'W03 requested reversal',
      );
      await AccountingService.reverseEntryForReference(
        referenceType: 'manual_journal',
        referenceId: referenceId,
        reason: 'W03 retry reversal',
      );

      final originalState = await database.customSelect(
        'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(originalId)],
      ).getSingle();
      expect(originalState.data['status'], 'reversed');
      final reversalId = originalState.data['reversed_by_entry_id'].toString();
      final reversalLines = await database.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines '
        'WHERE entry_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[Variable<String>(reversalId)],
      ).get();
      expect(reversalLines, hasLength(2));
      expect(reversalLines.first.data['account_id'], 'acc_rent_expense');
      expect((reversalLines.first.data['debit'] as num).toDouble(), 0);
      expect((reversalLines.first.data['credit'] as num).toDouble(), 84);
      expect(reversalLines.last.data['account_id'], 'acc_cash');
      expect((reversalLines.last.data['debit'] as num).toDouble(), 84);
      expect((reversalLines.last.data['credit'] as num).toDouble(), 0);
      expect(
        await _count(
          database,
          'journal_entries',
          where: "WHERE reversed_entry_id = '$originalId' "
              "AND status = 'posted' AND deleted_at = ''",
        ),
        1,
      );
    },
  );

  test(
    'concurrent manual journal posts each commit one balanced entry',
    () async {
      Future<void> post(String reference, double amount) =>
          AccountingService.createManualJournalEntry(
            entryDate: DateTime.utc(2037, 5, 17),
            description: 'W03 concurrent $reference',
            lines: <JournalLineDraft>[
              JournalLineDraft(
                accountId: 'acc_rent_expense',
                debit: amount,
                credit: 0,
              ),
              JournalLineDraft(
                accountId: 'acc_cash',
                debit: 0,
                credit: amount,
              ),
            ],
          );

      await Future.wait<void>(<Future<void>>[
        post('A', 32),
        post('B', 46),
      ]);
      final rows = await database.customSelect(
        '''
        SELECT je.description, jl.account_id, jl.debit, jl.credit
        FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.reference_type = 'manual_journal'
          AND je.description IN ('W03 concurrent A', 'W03 concurrent B')
          AND je.status = 'posted' AND je.deleted_at = ''
        ORDER BY je.description, jl.line_no
        ''',
      ).get();
      expect(rows, hasLength(4));
      final totalDebit = rows.fold<double>(
        0,
        (sum, row) => sum + (row.data['debit'] as num).toDouble(),
      );
      final totalCredit = rows.fold<double>(
        0,
        (sum, row) => sum + (row.data['credit'] as num).toDouble(),
      );
      expect(totalDebit, 78);
      expect(totalCredit, 78);
    },
  );

  test(
    'manual journal edit appends a replacement and reverses original postings',
    () async {
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2037, 6, 7),
        description: 'W03 original manual journal',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 41, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 41),
        ],
        createdBy: 'W03',
      );
      final original = await database.customSelect(
        '''
        SELECT id FROM journal_entries
        WHERE reference_type = 'manual_journal'
          AND description = 'W03 original manual journal' AND deleted_at = ''
        ''',
      ).getSingle();
      final originalId = original.data['id'].toString();

      final replacementId = await AccountingService.editManualJournalEntry(
        activeEntryId: originalId,
        entryDate: DateTime.utc(2037, 6, 8),
        description: 'W03 replacement manual journal',
        createdBy: 'W03',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 53, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 53),
        ],
      );
      expect(replacementId, isNot(originalId));
      final originalState = await database.customSelect(
        'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(originalId)],
      ).getSingle();
      expect(originalState.data['status'], 'reversed');
      expect(originalState.data['reversed_by_entry_id'], replacementId);
      final replacementLines = await database.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines '
        'WHERE entry_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[Variable<String>(replacementId)],
      ).get();
      expect(replacementLines, hasLength(2));
      expect(replacementLines.first.data['account_id'], 'acc_rent_expense');
      expect((replacementLines.first.data['debit'] as num).toDouble(), 53);
      expect(replacementLines.last.data['account_id'], 'acc_cash');
      expect((replacementLines.last.data['credit'] as num).toDouble(), 53);
      final trialBalance = await AccountingService.trialBalanceReport(
        from: DateTime.utc(2037, 6, 6),
        to: DateTime.utc(2037, 6, 10),
      );
      final expenseBalance = trialBalance.singleWhere(
        (row) => row.accountId == 'acc_rent_expense',
      );
      expect(expenseBalance.debit, 53);

      await expectLater(
        AccountingService.editManualJournalEntry(
          activeEntryId: originalId,
          entryDate: DateTime.utc(2037, 6, 9),
          description: 'Stale original must not edit again',
          lines: const <JournalLineDraft>[
            JournalLineDraft(accountId: 'acc_rent_expense', debit: 60, credit: 0),
            JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 60),
          ],
        ),
        throwsA(isA<StateError>()),
      );
      expect(
        await _count(
          database,
          'journal_entries',
          where: "WHERE description = 'Stale original must not edit again'",
        ),
        0,
      );
    },
  );

  test(
    'manual journal edit rejects an unbalanced replacement and preserves the active source',
    () async {
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2037, 6, 19),
        description: 'W03 unbalanced edit source',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 33, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 33),
        ],
      );
      final source = await database.customSelect(
        "SELECT id FROM journal_entries "
        "WHERE description = 'W03 unbalanced edit source' AND deleted_at = ''",
      ).getSingle();
      final sourceId = source.data['id'].toString();
      await expectLater(
        AccountingService.editManualJournalEntry(
          activeEntryId: sourceId,
          entryDate: DateTime.utc(2037, 6, 20),
          description: 'W03 rejected unbalanced replacement',
          lines: const <JournalLineDraft>[
            JournalLineDraft(accountId: 'acc_rent_expense', debit: 40, credit: 0),
            JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 39),
          ],
        ),
        throwsA(isA<ArgumentError>()),
      );
      final sourceState = await database.customSelect(
        'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sourceId)],
      ).getSingle();
      expect(sourceState.data['status'], 'posted');
      expect(sourceState.data['reversed_by_entry_id'], '');
      expect(
        await _count(
          database,
          'journal_entries',
          where: "WHERE description = 'W03 rejected unbalanced replacement'",
        ),
        0,
      );
    },
  );

  test(
    'two edits racing from the same posted journal cannot both replace it',
    () async {
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2037, 6, 17),
        description: 'W03 concurrent source journal',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 71, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 71),
        ],
      );
      final source = await database.customSelect(
        '''
        SELECT id FROM journal_entries
        WHERE reference_type = 'manual_journal'
          AND description = 'W03 concurrent source journal' AND deleted_at = ''
        ''',
      ).getSingle();
      final sourceId = source.data['id'].toString();

      Future<String?> replace(double amount, String description) async {
        try {
          return await AccountingService.editManualJournalEntry(
            activeEntryId: sourceId,
            entryDate: DateTime.utc(2037, 6, 18),
            description: description,
            lines: <JournalLineDraft>[
              JournalLineDraft(
                accountId: 'acc_rent_expense',
                debit: amount,
                credit: 0,
              ),
              JournalLineDraft(
                accountId: 'acc_cash',
                debit: 0,
                credit: amount,
              ),
            ],
          );
        } catch (_) {
          return null;
        }
      }

      final replacements = await Future.wait<String?>(<Future<String?>>[
        replace(72, 'W03 concurrent edit A'),
        replace(73, 'W03 concurrent edit B'),
      ]);
      final accepted = replacements.whereType<String>().toList();
      expect(accepted, hasLength(1));
      final sourceState = await database.customSelect(
        'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(sourceId)],
      ).getSingle();
      expect(sourceState.data['status'], 'reversed');
      expect(sourceState.data['reversed_by_entry_id'], accepted.single);
      expect(
        await _count(
          database,
          'journal_entries',
          where: "WHERE reference_type = 'manual_journal' "
              "AND reference_id LIKE '%:manual_edit:%' AND deleted_at = ''",
        ),
        1,
      );
    },
  );

  test(
    'period close records the closer and master data rejects unsupported tables',
    () async {
      await AccountingService.createAccountingPeriod(
        name: '  W03-period  ',
        startDate: DateTime.utc(2037, 7, 1),
        endDate: DateTime.utc(2037, 7, 31),
        createdBy: 'W03',
      );
      final period = await database.customSelect(
        "SELECT id, start_date, end_date, status FROM accounting_periods "
        "WHERE name = 'W03-period'",
      ).getSingle();
      final periodId = period.data['id'].toString();
      expect(period.data['status'], 'open');
      expect(
        DateTime.parse(period.data['start_date'].toString()).toUtc(),
        DateTime.utc(2037, 7, 1),
      );
      expect(
        DateTime.parse(period.data['end_date'].toString()).toUtc(),
        DateTime.utc(2037, 7, 31),
      );
      await AccountingService.closeAccountingPeriod(
        periodId: periodId,
        closedBy: 'W03-reviewer',
      );
      final closed = await database.customSelect(
        'SELECT status, closed_by FROM accounting_periods WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(periodId)],
      ).getSingle();
      expect(closed.data['status'], 'closed');
      expect(closed.data['closed_by'], 'W03-reviewer');

      await expectLater(
        AccountingService.createSimpleMasterData(
          table: 'accounts',
          code: 'W03-INVALID',
          name: 'Unsupported generic table',
        ),
        throwsA(isA<ArgumentError>()),
      );
      expect(
        await _count(
          database,
          'accounts',
          where: "WHERE code = 'W03-INVALID'",
        ),
        0,
      );
    },
  );

  test(
    'concurrent accounting period creation persists both independent date ranges',
    () async {
      await Future.wait<void>(<Future<void>>[
        AccountingService.createAccountingPeriod(
          name: 'W03 concurrent period A',
          startDate: DateTime.utc(2037, 8, 1),
          endDate: DateTime.utc(2037, 8, 31),
        ),
        AccountingService.createAccountingPeriod(
          name: 'W03 concurrent period B',
          startDate: DateTime.utc(2037, 9, 1),
          endDate: DateTime.utc(2037, 9, 30),
        ),
      ]);
      final periods = await database.customSelect(
        "SELECT name, start_date, end_date FROM accounting_periods "
        "WHERE name IN ('W03 concurrent period A', 'W03 concurrent period B') "
        'ORDER BY name',
      ).get();
      expect(periods, hasLength(2));
      expect(periods.first.data['name'], 'W03 concurrent period A');
      expect(
        DateTime.parse(periods.first.data['start_date'].toString()).toUtc(),
        DateTime.utc(2037, 8, 1),
      );
      expect(periods.last.data['name'], 'W03 concurrent period B');
      expect(
        DateTime.parse(periods.last.data['end_date'].toString()).toUtc(),
        DateTime.utc(2037, 9, 30),
      );
    },
  );

  test(
    'accounting period preserves supplied UTC date boundaries for an ordered period',
    () async {
      final suppliedStart = DateTime.utc(2037, 8, 2, 18);
      final suppliedEnd = DateTime.utc(2037, 8, 3, 6);
      await AccountingService.createAccountingPeriod(
        name: 'W03 ordered boundary',
        startDate: suppliedStart,
        endDate: suppliedEnd,
      );
      final stored = await database.customSelect(
        "SELECT start_date, end_date FROM accounting_periods "
        "WHERE name = 'W03 ordered boundary'",
      ).getSingle();
      expect(DateTime.parse(stored.data['start_date'].toString()).toUtc(),
          suppliedStart);
      expect(DateTime.parse(stored.data['end_date'].toString()).toUtc(),
          suppliedEnd);
      expect(
        DateTime.parse(stored.data['start_date'].toString())
            .isBefore(DateTime.parse(stored.data['end_date'].toString())),
        isTrue,
      );
    },
  );

  test(
    'failed period insert leaves no partial accounting-period row',
    () async {
      await database.customStatement('''
        CREATE TRIGGER w03_reject_period_insert
        BEFORE INSERT ON accounting_periods
        WHEN NEW.name = 'W03 failure injection'
        BEGIN
          SELECT RAISE(ABORT, 'W03 intentional period insert rejection');
        END;
      ''');
      await expectLater(
        AccountingService.createAccountingPeriod(
          name: 'W03 failure injection',
          startDate: DateTime.utc(2037, 8, 10),
          endDate: DateTime.utc(2037, 8, 20),
        ),
        throwsA(anything),
      );
      expect(
        await _count(
          database,
          'accounting_periods',
          where: "WHERE name = 'W03 failure injection'",
        ),
        0,
      );
    },
  );

  test(
    'ACC-014 forward correction preserves the closed period and original journal',
    () async {
      const storeId = 'ACC-014-STORE';
      const branchId = 'ACC-014-BRANCH';
      final originalDate = DateTime.utc(2025, 4, 10, 12);
      final correctionDate = DateTime.utc(2025, 5, 10, 12);
      await AccountingService.createManualJournalEntry(
        entryDate: originalDate,
        description: 'ACC-014 closed-period original',
        storeId: storeId,
        branchId: branchId,
        lines: const [
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 91, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 91),
        ],
      );
      final original = await database.customSelect(
        "SELECT * FROM journal_entries WHERE description = 'ACC-014 closed-period original'",
      ).getSingle();
      final originalId = original.read<String>('id');
      Future<List<Map<String, Object?>>> lines(String id) async {
        final rows = await database.customSelect(
          'SELECT account_id, debit, credit FROM journal_lines '
          'WHERE entry_id = ? ORDER BY line_no',
          variables: [Variable(id)],
        ).get();
        return rows.map((row) => row.data).toList();
      }

      final originalLines = await lines(originalId);
      await AccountingService.createAccountingPeriod(
        name: 'ACC-014 April',
        startDate: DateTime.utc(2025, 4, 1),
        endDate: DateTime.utc(2025, 4, 30, 23, 59, 59),
        storeId: storeId,
        branchId: branchId,
      );
      final period = await database.customSelect(
        "SELECT id FROM accounting_periods WHERE name = 'ACC-014 April'",
      ).getSingle();
      await AccountingService.closeAccountingPeriod(
        periodId: period.read<String>('id'),
        closedBy: 'ACC-014 supervisor',
      );
      Future<Map<String, Object?>> closedPeriod() async =>
          (await database.customSelect(
            "SELECT * FROM accounting_periods WHERE name = 'ACC-014 April'",
          ).getSingle()).data;
      final closed = await closedPeriod();
      expect(closed['status'], 'closed');
      await AccountingService.createAccountingPeriod(
        name: 'ACC-014 May',
        startDate: DateTime.utc(2025, 5, 1),
        endDate: DateTime.utc(2025, 5, 31, 23, 59, 59),
        storeId: storeId,
        branchId: branchId,
      );

      Future<String> correct(DateTime date) =>
          AccountingService.postClosedPeriodManualJournalCorrection(
            originalEntryId: originalId,
            correctionDate: date,
            reason: 'ACC-014 correct original while keeping April closed',
            createdBy: 'ACC-014 supervisor',
            storeId: storeId,
          );
      await expectLater(correct(originalDate), throwsStateError);
      final correctionId = await correct(correctionDate);
      await expectLater(correct(correctionDate), throwsStateError);
      final correction = await database.customSelect(
        "SELECT * FROM journal_entries WHERE reference_type = 'closed_period_correction'",
      ).getSingle();
      expect(correction.read<String>('id'), correctionId);
      expect(correction.read<String>('reference_id'), originalId);
      expect(correction.read<String>('reference_no'), original.read<String>('entry_no'));
      expect(correction.read<String>('entry_date'), correctionDate.toIso8601String());
      expect(correction.read<String>('status'), 'posted');
      expect(await lines(correctionId), [
        {'account_id': 'acc_rent_expense', 'debit': 0, 'credit': 91},
        {'account_id': 'acc_cash', 'debit': 91, 'credit': 0},
      ]);
      expect(await closedPeriod(), closed);
      expect(await lines(originalId), originalLines);
      final originalAfter = await database.customSelect(
        'SELECT * FROM journal_entries WHERE id = ?',
        variables: [Variable(originalId)],
      ).getSingle();
      expect(originalAfter.data, original.data);
    },
  );

  test(
    'closed period blocks reversal without changing the original journal',
    () async {
      final now = DateTime.now().toUtc();
      await AccountingService.createManualJournalEntry(
        entryDate: now.subtract(const Duration(days: 30)),
        description: 'W03 closed-period reversal source',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 91, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 91),
        ],
      );
      final original = await database.customSelect(
        '''
        SELECT id, reference_id FROM journal_entries
        WHERE reference_type = 'manual_journal'
          AND description = 'W03 closed-period reversal source' AND deleted_at = ''
        ''',
      ).getSingle();
      final originalId = original.data['id'].toString();
      final referenceId = original.data['reference_id'].toString();
      await AccountingService.createAccountingPeriod(
        name: 'W03 reversal lock',
        startDate: now.subtract(const Duration(days: 2)),
        endDate: now.add(const Duration(days: 2)),
      );
      final period = await database.customSelect(
        "SELECT id FROM accounting_periods WHERE name = 'W03 reversal lock'",
      ).getSingle();
      await AccountingService.closeAccountingPeriod(
        periodId: period.data['id'].toString(),
        closedBy: 'W03',
      );

      await expectLater(
        AccountingService.reverseEntryForReference(
          referenceType: 'manual_journal',
          referenceId: referenceId,
          reason: 'must be denied by closed period',
        ),
        throwsA(isA<StateError>()),
      );
      final after = await database.customSelect(
        'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(originalId)],
      ).getSingle();
      expect(after.data['status'], 'posted');
      expect(after.data['reversed_by_entry_id'], '');
      expect(
        await _count(
          database,
          'journal_entries',
          where: "WHERE reversed_entry_id = '$originalId' "
              "AND status = 'posted' AND deleted_at = ''",
        ),
        0,
      );
    },
  );

  test(
    'cost center and branch creation persist independently and reject duplicate codes',
    () async {
      await AccountingService.createSimpleMasterData(
        table: 'cost_centers',
        code: 'w03-cc',
        name: 'W03 Cost Center',
      );
      await AccountingService.createSimpleMasterData(
        table: 'accounting_branches',
        code: 'w03-br',
        name: 'W03 Branch',
      );
      await expectLater(
        AccountingService.createSimpleMasterData(
          table: 'accounting_branches',
          code: 'w03-br',
          name: 'Duplicate branch',
        ),
        throwsA(anything),
      );
      final center = await database.customSelect(
        "SELECT code, name, is_active FROM cost_centers WHERE code = 'W03-CC'",
      ).getSingle();
      final branch = await database.customSelect(
        "SELECT code, name, is_active FROM accounting_branches WHERE code = 'W03-BR'",
      ).getSingle();
      expect(center.data['name'], 'W03 Cost Center');
      expect(center.data['is_active'], 1);
      expect(branch.data['name'], 'W03 Branch');
      expect(branch.data['is_active'], 1);
      expect(
        await _count(
          database,
          'accounting_branches',
          where: "WHERE code = 'W03-BR'",
        ),
        1,
      );

      Future<bool> createMaster(String table, String code, String name) async {
        try {
          await AccountingService.createSimpleMasterData(
            table: table,
            code: code,
            name: name,
          );
          return true;
        } catch (_) {
          return false;
        }
      }

      final centerRace = await Future.wait<bool>(<Future<bool>>[
        createMaster('cost_centers', 'W03-RACE-CC', 'Concurrent center A'),
        createMaster('cost_centers', 'W03-RACE-CC', 'Concurrent center B'),
      ]);
      final branchRace = await Future.wait<bool>(<Future<bool>>[
        createMaster('accounting_branches', 'W03-RACE-BR', 'Concurrent branch A'),
        createMaster('accounting_branches', 'W03-RACE-BR', 'Concurrent branch B'),
      ]);
      expect(centerRace.where((created) => created), hasLength(1));
      expect(branchRace.where((created) => created), hasLength(1));
      expect(
        await _count(
          database,
          'cost_centers',
          where: "WHERE code = 'W03-RACE-CC'",
        ),
        1,
      );
      expect(
        await _count(
          database,
          'accounting_branches',
          where: "WHERE code = 'W03-RACE-BR'",
        ),
        1,
      );

      await expectLater(
        AccountingService.createSimpleMasterData(
          table: 'cost_centers',
          code: 'w03-cc',
          name: 'Duplicate center',
        ),
        throwsA(anything),
      );
      expect(
        await _count(
          database,
          'cost_centers',
          where: "WHERE code = 'W03-CC'",
        ),
        1,
      );
    },
  );

  test(
    'default VAT setting enforces permissions, clamps boundaries and persists repeat updates',
    () async {
      final denied = TestBusinessSessionContext(permissions: <String>{});
      final allowed = TestBusinessSessionContext();
      final before = await AccountingService.readDefaultVatRatePercent();

      await expectLater(
        AccountingService.updateDefaultVatRatePercent(
          8,
          authorization: denied,
        ),
        throwsA(isA<StateError>()),
      );
      expect(await AccountingService.readDefaultVatRatePercent(), before);

      await AccountingService.updateDefaultVatRatePercent(
        -4,
        authorization: allowed,
      );
      expect(await AccountingService.readDefaultVatRatePercent(), 0);
      await AccountingService.updateDefaultVatRatePercent(
        125,
        authorization: allowed,
      );
      await AccountingService.updateDefaultVatRatePercent(
        125,
        authorization: allowed,
      );
      expect(await AccountingService.readDefaultVatRatePercent(), 100);
      final setting = await database.customSelect(
        "SELECT value FROM accounting_settings WHERE key = 'default_vat_rate_percent'",
      ).getSingle();
      expect(double.parse(setting.data['value'].toString()), 100);
      await Future.wait<void>(<Future<void>>[
        AccountingService.updateDefaultVatRatePercent(
          13,
          authorization: allowed,
        ),
        AccountingService.updateDefaultVatRatePercent(
          22,
          authorization: allowed,
        ),
      ]);
      expect(await AccountingService.readDefaultVatRatePercent(), anyOf(13, 22));
      expect(
        await _count(
          database,
          'accounting_settings',
          where: "WHERE key = 'default_vat_rate_percent'",
        ),
        1,
      );
    },
  );

  test(
    'account role change rejects grouping accounts and survives foundation reinitialization',
    () async {
      final customRevenue = await AccountingService.createAccount(
        code: 'W03-REV',
        name: 'W03 revenue',
        type: 'revenue',
        normalBalance: 'credit',
        parentId: 'acc_revenue',
      );
      final prior = await AccountingService.resolveAccountRole('sales_revenue');
      await expectLater(
        AccountingService.updateAccountRole(
          roleKey: 'sales_revenue',
          accountId: 'acc_revenue',
        ),
        throwsA(isA<StateError>()),
      );
      expect(await AccountingService.resolveAccountRole('sales_revenue'), prior);

      await AccountingService.updateAccountRole(
        roleKey: 'sales_revenue',
        accountId: customRevenue.id,
      );
      await database.initializeFoundation();
      expect(
        await AccountingService.resolveAccountRole('sales_revenue'),
        customRevenue.id,
      );
      expect(
        (await AccountingService.readDefaultAccountMap())['default_sales_account_id'],
        customRevenue.id,
      );
      expect(AccountingAccountRole.byKey('sales_revenue'), isNotNull);
    },
  );

  test(
    'concurrent role changes never split the semantic role from its legacy setting',
    () async {
      final first = await AccountingService.createAccount(
        code: 'W03-ROLE-A',
        name: 'W03 role A',
        type: 'revenue',
        normalBalance: 'credit',
      );
      final second = await AccountingService.createAccount(
        code: 'W03-ROLE-B',
        name: 'W03 role B',
        type: 'revenue',
        normalBalance: 'credit',
      );
      final outcomes = await Future.wait<bool>(<Future<bool>>[
        AccountingService.updateAccountRole(
          roleKey: 'sales_revenue',
          accountId: first.id,
        ).then((_) => true, onError: (_) => false),
        AccountingService.updateAccountRole(
          roleKey: 'sales_revenue',
          accountId: second.id,
        ).then((_) => true, onError: (_) => false),
      ]);
      expect(outcomes, contains(true));
      final role = (await AccountingService.readAccountRoleMap())[
        'role_sales_revenue_account_id'];
      final legacy = (await AccountingService.readDefaultAccountMap())[
        'default_sales_account_id'];
      expect(role, anyOf(first.id, second.id));
      expect(legacy, role);
    },
  );

  test(
    'SQLite foundation initialization leaves seeded accounts and account roles stable on repeat',
    () async {
      final accountsBefore = await _count(database, 'accounts');
      final roleMapBefore = await AccountingService.readAccountRoleMap();
      expect(accountsBefore, greaterThan(0));
      expect(roleMapBefore, isNotEmpty);

      await database.initializeFoundation();
      await Future.wait<void>(<Future<void>>[
        database.initializeFoundation(),
        database.initializeFoundation(),
      ]);

      expect(await _count(database, 'accounts'), accountsBefore);
      expect(await AccountingService.readAccountRoleMap(), roleMapBefore);
      expect(await AccountingService.validateAccountRoleConfiguration(), isEmpty);
    },
  );

  test(
    'foundation initialization recovers after an aborted default account seed',
    () async {
      final interrupted = VentioDriftDatabase(NativeDatabase.memory());
      await interrupted.customStatement('''
        CREATE TABLE accounts (
          id TEXT PRIMARY KEY NOT NULL,
          code TEXT NOT NULL,
          name TEXT NOT NULL,
          type TEXT NOT NULL,
          subtype TEXT NOT NULL DEFAULT '',
          parent_id TEXT NOT NULL DEFAULT '',
          normal_balance TEXT NOT NULL,
          currency TEXT NOT NULL DEFAULT 'USD',
          is_system INTEGER NOT NULL DEFAULT 0,
          is_postable INTEGER NOT NULL DEFAULT 1,
          is_active INTEGER NOT NULL DEFAULT 1,
          description TEXT NOT NULL DEFAULT '',
          created_at TEXT NOT NULL,
          updated_at TEXT NOT NULL,
          deleted_at TEXT NOT NULL DEFAULT '',
          device_id TEXT NOT NULL DEFAULT '',
          sync_status TEXT NOT NULL DEFAULT '',
          store_id TEXT NOT NULL DEFAULT '',
          branch_id TEXT NOT NULL DEFAULT '',
          version INTEGER NOT NULL DEFAULT 1
        )
      ''');
      await interrupted.customStatement('''
        CREATE TRIGGER w03_abort_account_seed
        BEFORE INSERT ON accounts
        WHEN NEW.id = 'acc_assets'
        BEGIN
          SELECT RAISE(ABORT, 'W03 injected accounting seed failure');
        END
      ''');

      await expectLater(
        interrupted.initializeFoundation(),
        throwsA(anything),
      );
      expect(
        await _count(interrupted, 'accounts'),
        0,
        reason: 'The first rejected seed row must not be partially written.',
      );
      expect(await _count(interrupted, 'accounting_settings'), 0);
      expect(await _count(interrupted, 'payment_accounts'), 0);

      await interrupted.customStatement('DROP TRIGGER w03_abort_account_seed');
      await interrupted.initializeFoundation();
      final seededAccount = await interrupted.customSelect(
        "SELECT id, name FROM accounts WHERE id = 'acc_assets'",
      ).getSingle();
      expect(seededAccount.data['id'], 'acc_assets');
      expect(seededAccount.data['name'], 'الأصول');
      expect(
        await _count(interrupted, 'accounting_settings'),
        greaterThan(0),
      );
      expect(await _count(interrupted, 'payment_accounts'), greaterThan(0));
      await interrupted.close();
    },
  );

  test(
    'foundation migration restores designated Arabic labels on legacy accounting defaults',
    () async {
      await database.customUpdate(
        "UPDATE accounts SET name = 'Cash', description = '' "
        "WHERE id = 'acc_cash'",
      );
      await database.customUpdate(
        "UPDATE payment_accounts SET name = 'Cash Drawer', notes = '' "
        "WHERE id = 'pa_cash'",
      );
      await database.customUpdate(
        "UPDATE cost_centers SET name = 'Main Cost Center' WHERE id = 'cc_main'",
      );
      await database.customUpdate(
        "UPDATE accounting_branches SET name = 'Main Branch' WHERE id = 'br_main'",
      );

      await database.initializeFoundation();

      final account = await database.customSelect(
        "SELECT name, description FROM accounts WHERE id = 'acc_cash'",
      ).getSingle();
      final payment = await database.customSelect(
        "SELECT name, notes FROM payment_accounts WHERE id = 'pa_cash'",
      ).getSingle();
      final center = await database.customSelect(
        "SELECT name FROM cost_centers WHERE id = 'cc_main'",
      ).getSingle();
      final branch = await database.customSelect(
        "SELECT name FROM accounting_branches WHERE id = 'br_main'",
      ).getSingle();
      expect(account.data['name'], 'النقدية');
      expect(account.data['description'], 'حساب افتراضي أساسي للمحاسبة');
      expect(payment.data['name'], 'درج النقد');
      expect(payment.data['notes'], 'حساب دفع افتراضي للمحاسبة المتقدمة');
      expect(center.data['name'], 'مركز التكلفة الرئيسي');
      expect(branch.data['name'], 'الفرع الرئيسي');
    },
  );

  test(
    'accounting records survive a real SQLite close and reopen',
    () async {
      final directory = await Directory.systemTemp.createTemp('w03_restart_');
      final file = File('${directory.path}${Platform.pathSeparator}accounting.sqlite');
      try {
        await SqliteMigrationManager.resetForTesting();
        database = VentioDriftDatabase(NativeDatabase(file));
        await database.initializeFoundation();
        SqliteMigrationManager.useDatabaseForTesting(database);

        final account = await AccountingService.createAccount(
          code: 'W03-RESTART',
          name: 'W03 durable account',
          type: 'expense',
          normalBalance: 'debit',
        );
        await AccountingService.updateAccount(
          accountId: account.id,
          code: 'W03-RESTART',
          name: 'W03 edited durable account',
          type: 'expense',
          normalBalance: 'debit',
        );
        final inactiveAccount = await AccountingService.createAccount(
          code: 'W03-RESTART-INACTIVE',
          name: 'W03 inactive durable account',
          type: 'expense',
          normalBalance: 'debit',
        );
        await AccountingService.setAccountActive(
          accountId: inactiveAccount.id,
          active: false,
        );
        final deletedAccount = await AccountingService.createAccount(
          code: 'W03-RESTART-DELETED',
          name: 'W03 deleted durable account',
          type: 'expense',
          normalBalance: 'debit',
        );
        await AccountingService.deleteAccount(deletedAccount.id);
        await AccountingService.updateAccountRole(
          roleKey: 'sales_revenue',
          accountId: 'acc_sales',
        );
        await AccountingService.createSimpleMasterData(
          table: 'cost_centers',
          code: 'W03-R-CC',
          name: 'Restart Center',
        );
        await AccountingService.createSimpleMasterData(
          table: 'accounting_branches',
          code: 'W03-R-BR',
          name: 'Restart Branch',
        );
        await AccountingService.updateDefaultVatRatePercent(
          7.5,
          authorization: TestBusinessSessionContext(),
        );
        await AccountingService.createAccountingPeriod(
          name: 'W03 restart period',
          startDate: DateTime.utc(2037, 9, 1),
          endDate: DateTime.utc(2037, 9, 30),
        );
        final period = await database.customSelect(
          "SELECT id FROM accounting_periods WHERE name = 'W03 restart period'",
        ).getSingle();
        final periodId = period.data['id'].toString();
        await AccountingService.createManualJournalEntry(
          entryDate: DateTime.utc(2037, 9, 10),
          description: 'W03 durable manual journal',
          lines: const <JournalLineDraft>[
            JournalLineDraft(accountId: 'acc_rent_expense', debit: 18, credit: 0),
            JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 18),
          ],
        );
        final journal = await database.customSelect(
          "SELECT id FROM journal_entries "
          "WHERE description = 'W03 durable manual journal' AND deleted_at = ''",
        ).getSingle();
        final replacementId = await AccountingService.editManualJournalEntry(
          activeEntryId: journal.data['id'].toString(),
          entryDate: DateTime.utc(2037, 9, 11),
          description: 'W03 durable replacement journal',
          lines: const <JournalLineDraft>[
            JournalLineDraft(accountId: 'acc_rent_expense', debit: 19, credit: 0),
            JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 19),
          ],
        );
        await AccountingService.closeAccountingPeriod(
          periodId: periodId,
          closedBy: 'W03-restart',
        );
        final countBeforeClose = await _count(
          database,
          'accounts',
          where: "WHERE id = '${account.id}' AND deleted_at = ''",
        );
        expect(countBeforeClose, 1);

        await SqliteMigrationManager.resetForTesting();
        database = VentioDriftDatabase(NativeDatabase(file));
        await database.initializeFoundation();
        SqliteMigrationManager.useDatabaseForTesting(database);

        expect(
          (await AccountingService.listAccounts(activeOnly: false))
              .singleWhere((row) => row.id == account.id)
              .name,
          'W03 edited durable account',
        );
        expect(
          (await AccountingService.listAccounts(activeOnly: false))
              .singleWhere((row) => row.id == inactiveAccount.id)
              .isActive,
          isFalse,
        );
        expect(
          await _count(
            database,
            'accounts',
            where: "WHERE id = '${deletedAccount.id}' AND deleted_at <> ''",
          ),
          1,
        );
        expect(
          await AccountingService.resolveAccountRole('sales_revenue'),
          'acc_sales',
        );
        expect(
          await _count(
            database,
            'accounts',
            where: "WHERE id = 'acc_cash' AND deleted_at = ''",
          ),
          1,
        );
        expect(await AccountingService.validateAccountRoleConfiguration(), isEmpty);
        expect(
          await AccountingService.readDefaultVatRatePercent(),
          7.5,
        );
        expect(
          await _count(
            database,
            'cost_centers',
            where: "WHERE code = 'W03-R-CC'",
          ),
          1,
        );
        expect(
          await _count(
            database,
            'accounting_branches',
            where: "WHERE code = 'W03-R-BR'",
          ),
          1,
        );
        expect(
          await _count(
            database,
            'journal_entries',
            where: "WHERE id = '$replacementId' "
                "AND status = 'posted' AND deleted_at = ''",
          ),
          1,
        );
        final originalAfterRestart = await database.customSelect(
          'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(journal.data['id'].toString())],
        ).getSingle();
        expect(originalAfterRestart.data['status'], 'reversed');
        expect(originalAfterRestart.data['reversed_by_entry_id'], replacementId);
        expect(
          await _count(
            database,
            'accounting_periods',
            where: "WHERE name = 'W03 restart period' AND status = 'closed'",
          ),
          1,
        );
      } finally {
        await SqliteMigrationManager.resetForTesting();
        await directory.delete(recursive: true);
        database = await _openW03Database();
      }
    },
  );
}
