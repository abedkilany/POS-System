import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/journal_entry.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'ACC-022.cross_module AccountingPage branch scopes a posted journal in General Ledger',
    (tester) async {
      tester.view.physicalSize = const Size(1500, 1050);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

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

      await tester.tap(find.text('Accounting operations').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      await tester.tap(find.widgetWithText(FilledButton, tr.text('branch')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      const branchCode = 'M01-W1-ACC022-NORTH';
      const branchName = 'M01 W1 ACC022 North Branch';
      final fields = find.byType(TextField);
      final fieldCount = fields.evaluate().length;
      await tester.enterText(fields.at(fieldCount - 2), branchCode);
      await tester.enterText(fields.at(fieldCount - 1), branchName);
      await tester.tap(find.widgetWithText(FilledButton, tr.text('create')));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final database = SqliteMigrationManager.database!;
      final persistedBranch = await database.customSelect(
        'SELECT id, code, name FROM accounting_branches '
        'WHERE code = ? AND deleted_at = \'\'',
        variables: const <Variable<Object>>[
          Variable<String>(branchCode),
        ],
      ).getSingle();
      final branchId = persistedBranch.read<String>('id');
      expect(persistedBranch.read<String>('code'), branchCode);
      expect(persistedBranch.read<String>('name'), branchName);

      final accounts = (await AccountingService.listAccounts())
          .where((account) => account.isPostable)
          .toList(growable: false);
      expect(accounts.length, greaterThanOrEqualTo(2));
      const targetDescription = 'M01-W1-ACC022 branch-scoped posted journal';
      const controlDescription = 'M01-W1-ACC022 unscoped control journal';
      final entryDate = DateTime.now();
      Future<void> post(String description, {String branch = ''}) =>
          AccountingService.createManualJournalEntry(
            entryDate: entryDate,
            description: description,
            storeId: store.runtime.identity.storeId,
            branchId: branch,
            lines: <JournalLineDraft>[
              JournalLineDraft(
                  accountId: accounts[0].id, debit: 37, credit: 0),
              JournalLineDraft(
                  accountId: accounts[1].id, debit: 0, credit: 37),
            ],
          );

      await post(targetDescription, branch: branchId);
      await post(controlDescription);

      final directScope = await database.customSelect(
        '''
        SELECT je.id, je.reference_id, je.description, je.status, je.branch_id,
               jl.account_id, jl.debit, jl.credit
        FROM journal_entries je
        JOIN journal_lines jl ON jl.entry_id = je.id
        WHERE je.description IN (?, ?) AND je.deleted_at = ''
        ORDER BY je.description, jl.line_no
        ''',
        variables: const <Variable<Object>>[
          Variable<String>(targetDescription),
          Variable<String>(controlDescription),
        ],
      ).get();
      final targetRows = directScope
          .where((row) => row.read<String>('description') == targetDescription)
          .toList(growable: false);
      final controlRows = directScope
          .where((row) => row.read<String>('description') == controlDescription)
          .toList(growable: false);
      expect(targetRows, hasLength(2));
      expect(controlRows, hasLength(2));
      expect(targetRows.every((row) =>
          row.read<String>('status') == 'posted' &&
          row.read<String>('branch_id') == branchId), isTrue);
      expect(controlRows.every((row) => row.read<String>('branch_id').isEmpty),
          isTrue);
      expect(targetRows.map((row) => row.read<double>('debit')).toList(),
          containsAll(<double>[37, 0]));
      expect(targetRows.map((row) => row.read<double>('credit')).toList(),
          containsAll(<double>[0, 37]));

      final scopedReport = await AccountingService.generalLedgerReport(
        branchId: branchId,
      );
      final reportLines = scopedReport.expand((account) => account.lines);
      final targetReportLines = reportLines
          .where((line) => line.description == targetDescription)
          .toList(growable: false);
      final controlReportLines = reportLines
          .where((line) => line.description == controlDescription)
          .toList(growable: false);
      expect(targetReportLines, hasLength(2));
      expect(controlReportLines, isEmpty);
      expect(targetReportLines.map((line) => line.referenceId).toSet(),
          <String>{targetRows.first.read<String>('reference_id')});
      expect(targetReportLines.map((line) => line.debit),
          containsAll(<double>[37, 0]));
      expect(targetReportLines.map((line) => line.credit),
          containsAll(<double>[0, 37]));
    },
  );
}
