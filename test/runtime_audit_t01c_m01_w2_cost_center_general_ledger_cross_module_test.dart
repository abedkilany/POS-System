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
    'AUD-T01C-M01-W2-ACC021-CROSS owner-created cost center scopes general ledger entries',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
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
      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      await tester.tap(find.text('Financial reports'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting administration').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('cost_center')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      const costCenterCode = 'M01-W2-ACC021-CENTER';
      const costCenterName = 'M01 W2 general ledger cost center';
      await tester.enterText(find.byType(TextField).first, costCenterCode);
      await tester.enterText(find.byType(TextField).last, costCenterName);
      await tester.tap(find.text(tr.text('create')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final center = await db.customSelect(
        'SELECT id, code, name, is_active FROM cost_centers WHERE code = ?',
        variables: const <Variable<Object>>[
          Variable<String>(costCenterCode),
        ],
      ).getSingle();
      final costCenterId = center.read<String>('id');
      expect(center.read<String>('name'), costCenterName);
      expect((center.data['is_active'] as num).toInt(), 1);

      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.utc(2047, 4, 15),
        description: 'M01 W2 cost center report journal',
        lines: <JournalLineDraft>[
          JournalLineDraft(
            accountId: 'acc_rent_expense',
            debit: 42,
            credit: 0,
            costCenterId: costCenterId,
          ),
          const JournalLineDraft(
            accountId: 'acc_cash',
            debit: 0,
            credit: 42,
          ),
        ],
      );

      final persisted = await db.customSelect(
        '''
        SELECT je.reference_id, jl.account_id, jl.cost_center_id, jl.debit, jl.credit
        FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.description = 'M01 W2 cost center report journal'
          AND je.status = 'posted' AND je.deleted_at = ''
        ORDER BY jl.line_no
        ''',
      ).get();
      expect(persisted, hasLength(2));
      final persistedExpense = persisted.singleWhere(
        (row) => row.read<String>('account_id') == 'acc_rent_expense',
      );
      expect(persistedExpense.read<String>('cost_center_id'), costCenterId);
      expect((persistedExpense.data['debit'] as num).toDouble(), 42);

      final report = await AccountingService.generalLedgerReport(
        costCenterId: costCenterId,
      );
      final reportLines = report.expand((account) => account.lines).toList();
      expect(reportLines, hasLength(1));
      expect(
        reportLines.single.referenceId,
        persistedExpense.read<String>('reference_id'),
      );
      expect(reportLines.single.debit, 42);
      expect(reportLines.single.credit, 0);
      expect(report.singleWhere((account) => account.accountId == 'acc_rent_expense').totalDebit, 42);
    },
  );
}
