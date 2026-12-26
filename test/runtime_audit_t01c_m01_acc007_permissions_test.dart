import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/journal_entry.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Widget _wrap(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

Future<Map<String, Object?>> _journalSnapshot(String journalId) async {
  final database = SqliteMigrationManager.database!;
  final journal = await database.customSelect(
    'SELECT id, status, reversed_by_entry_id, description '
    'FROM journal_entries WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(journalId)],
  ).getSingle();
  final lines = await database.customSelect(
    'SELECT account_id, debit, credit FROM journal_lines '
    'WHERE entry_id = ? ORDER BY line_no',
    variables: <Variable<Object>>[Variable<String>(journalId)],
  ).get();
  return <String, Object?>{
    'journal': Map<String, Object?>.from(journal.data),
    'lines': lines.map((row) => Map<String, Object?>.from(row.data)).toList(),
  };
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-ACC007-PERMISSIONS only accounting managers see manual journal edit and source stays unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1400, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await AccountingService.createManualJournalEntry(
        entryDate: DateTime.now(),
        description: 'T01C ACC007 permission journal',
        lines: const <JournalLineDraft>[
          JournalLineDraft(accountId: 'acc_rent_expense', debit: 41, credit: 0),
          JournalLineDraft(accountId: 'acc_cash', debit: 0, credit: 41),
        ],
      );
      final journal = await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM journal_entries "
        "WHERE reference_type = 'manual_journal' "
        "AND description = 'T01C ACC007 permission journal' AND deleted_at = ''",
      ).getSingle();
      final journalId = journal.data['id'].toString();
      final before = await _journalSnapshot(journalId);

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 't01c-acc007-viewer',
          fullName: 'Accounting viewer',
          username: 't01c-acc007-viewer',
          passwordHash: '',
          roleId: 't01c-acc007-viewer-role',
        ),
        currentRole: 'Accounting viewer',
        permissions: const <String>{AppPermission.accountingView},
        rememberLogin: false,
      );

      await tester.pumpWidget(_wrap(AccountingPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting operations'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Journal entries').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byTooltip('Edit manual journal'), findsNothing);
      expect(await _journalSnapshot(journalId), before);

      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 't01c-acc007-manager',
          fullName: 'Accounting manager',
          username: 't01c-acc007-manager',
          passwordHash: '',
          roleId: 't01c-acc007-manager-role',
        ),
        currentRole: 'Accounting manager',
        permissions: const <String>{
          AppPermission.accountingView,
          AppPermission.accountingManage,
        },
        rememberLogin: false,
      );
      await tester.pump();
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byTooltip('Edit manual journal'), findsOneWidget);
      expect(await _journalSnapshot(journalId), before);
      expect(tester.takeException(), isNull);
    },
  );
}
