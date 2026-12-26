import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/journal_entry.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W3-ACC007-NORMAL: journal edit from the entries page posts a linked replacement',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const originalDescription = 'M01 W3 UI journal edit original';
      const replacementDescription = 'M01 W3 UI journal edit replacement';
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.now(),
        description: originalDescription,
        createdBy: 'M01 W3 audit',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 31, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 31),
        ],
      );
      final database = SqliteMigrationManager.database!;
      final originalRow = await database.customSelect(
        "SELECT id FROM journal_entries WHERE description = ? AND status = 'posted' AND deleted_at = ''",
        variables: const <Variable<Object>>[
          Variable<String>(originalDescription),
        ],
      ).getSingle();
      final originalId = originalRow.read<String>('id');

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting operations').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Journal entries').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final editButton = find.byTooltip('Edit manual journal');
      expect(editButton, findsOneWidget);
      await tester.tap(editButton);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Edit manual journal'), findsOneWidget);
      expect(find.text('31.00'), findsOneWidget);
      await tester.enterText(find.byType(TextField).first, replacementDescription);
      await tester.enterText(find.byType(TextField).last, '47');
      await tester.tap(find.text('Save').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final originalState = await database.customSelect(
        'SELECT status, reversed_by_entry_id FROM journal_entries WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(originalId)],
      ).getSingle();
      final replacement = await database.customSelect(
        "SELECT id, status, reference_type, description FROM journal_entries WHERE description = ? AND deleted_at = ''",
        variables: const <Variable<Object>>[
          Variable<String>(replacementDescription),
        ],
      ).getSingle();
      final replacementId = replacement.read<String>('id');
      final replacementLines = await database.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines WHERE entry_id = ? ORDER BY line_no',
        variables: <Variable<Object>>[Variable<String>(replacementId)],
      ).get();

      expect(originalState.read<String>('status'), 'reversed');

      // AUD-T01C-M01-W3-ACC007-REVERSAL
      final reversal = await database.customSelect(
        '''
        SELECT id, reference_type, status
        FROM journal_entries
        WHERE reversed_entry_id = ? AND status = 'posted' AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(originalId)],
      ).getSingle();
      final reversalId = reversal.read<String>('id');
      final reversalLines = await database.customSelect(
        '''
        SELECT account_id, debit, credit
        FROM journal_lines WHERE entry_id = ? ORDER BY line_no
        ''',
        variables: <Variable<Object>>[Variable<String>(reversalId)],
      ).get();
      expect(reversal.read<String>('reference_type'), 'manual_journal_reversal');
      expect(reversal.read<String>('status'), 'posted');
      expect(reversalId, originalState.read<String>('reversed_by_entry_id'));
      expect(reversalLines, hasLength(2));
      expect(reversalLines[0].read<String>('account_id'), 'acc_rent_expense');
      expect(reversalLines[0].read<double>('debit'), 0);
      expect(reversalLines[0].read<double>('credit'), 31);
      expect(reversalLines[1].read<String>('account_id'), 'acc_cash');
      expect(reversalLines[1].read<double>('debit'), 31);
      expect(reversalLines[1].read<double>('credit'), 0);

      expect(replacementId, isNot(originalId));
      expect(replacement.read<String>('status'), 'posted');
      expect(replacement.read<String>('reference_type'), 'manual_journal');
      expect(replacementLines, hasLength(2));
      expect(replacementLines[0].read<String>('account_id'), 'acc_rent_expense');
      expect(replacementLines[0].read<double>('debit'), 47);
      expect(replacementLines[0].read<double>('credit'), 0);
      expect(replacementLines[1].read<String>('account_id'), 'acc_cash');
      expect(replacementLines[1].read<double>('debit'), 0);
      expect(replacementLines[1].read<double>('credit'), 47);
      expect(find.text(replacementDescription), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
