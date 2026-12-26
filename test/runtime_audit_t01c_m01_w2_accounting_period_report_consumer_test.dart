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
    'AUD-T01C-M01-W2-ACC020-CROSS created periods drive the trial balance report range',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final januaryAccount = await AccountingService.createAccount(
        code: 'M01-W2-PERIOD-JAN',
        name: 'M01 W2 January period report account',
        type: 'expense',
        normalBalance: 'debit',
      );
      final februaryAccount = await AccountingService.createAccount(
        code: 'M01-W2-PERIOD-FEB',
        name: 'M01 W2 February period report account',
        type: 'expense',
        normalBalance: 'debit',
      );
      await AccountingService.createAccountingPeriod(
        name: 'M01 W2 January report period',
        startDate: DateTime.utc(2038, 1, 1),
        endDate: DateTime.utc(2038, 1, 31, 23, 59, 59),
        createdBy: 'M01 W2 period owner',
      );
      await AccountingService.createAccountingPeriod(
        name: 'M01 W2 February report period',
        startDate: DateTime.utc(2038, 2, 1),
        endDate: DateTime.utc(2038, 2, 28, 23, 59, 59),
        createdBy: 'M01 W2 period owner',
      );
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2038, 1, 15),
        description: 'M01 W2 January report fixture',
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: januaryAccount.id,
            debit: 31,
            credit: 0,
          ),
          const JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 31),
        ],
      );
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2038, 2, 15),
        description: 'M01 W2 February report fixture',
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: februaryAccount.id,
            debit: 47,
            credit: 0,
          ),
          const JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 47),
        ],
      );

      final sourceRows = await db.customSelect(
        '''
        SELECT period.name, je.entry_date, jl.account_name, jl.debit
        FROM accounting_periods period
        JOIN journal_entries je
          ON datetime(je.entry_date) >= datetime(period.start_date)
         AND datetime(je.entry_date) <= datetime(period.end_date)
         AND je.reference_type = 'manual_journal'
         AND je.deleted_at = '' AND je.status = 'posted'
        JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE period.name IN (
          'M01 W2 January report period', 'M01 W2 February report period'
        ) AND jl.debit > 0
        ORDER BY period.start_date
        ''',
      ).get();
      expect(sourceRows, hasLength(2));
      expect(sourceRows.first.read<String>('account_name'), januaryAccount.name);
      expect(sourceRows.last.read<String>('account_name'), februaryAccount.name);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Financial reports'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.tap(find.text('This month'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting period').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('M01 W2 January report period'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(januaryAccount.name), findsOneWidget);
      expect(find.text(februaryAccount.name), findsNothing);

      await tester.tap(find.text('M01 W2 January report period'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('M01 W2 February report period'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(januaryAccount.name), findsNothing);
      expect(find.text(februaryAccount.name), findsOneWidget);
    },
  );
}
