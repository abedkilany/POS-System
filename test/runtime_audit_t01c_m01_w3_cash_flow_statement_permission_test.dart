import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/journal_entry.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _referenceId = 'audit-w3-rpt004-permission-source';
const _description = 'M01 W3 cash-flow permission source fixture';

Future<Map<String, Object?>> _persistedSourceSnapshot() async {
  final entry = await SqliteMigrationManager.database!.customSelect(
    "SELECT id, status, deleted_at FROM journal_entries "
    "WHERE reference_type = 'audit_rpt004_permission' AND reference_id = ?",
    variables: const <Variable<Object>>[Variable<String>(_referenceId)],
  ).getSingle();
  final lines = await SqliteMigrationManager.database!.customSelect(
    'SELECT account_id, debit, credit FROM journal_lines WHERE entry_id = ? '
    'ORDER BY line_no',
    variables: <Variable<Object>>[
      Variable<String>(entry.read<String>('id')),
    ],
  ).get();
  return <String, Object?>{
    'id': entry.read<String>('id'),
    'status': entry.read<String>('status'),
    'deleted_at': entry.read<String>('deleted_at'),
    'lines': lines
        .map((row) => <Object?>[
              row.read<String>('account_id'),
              row.read<double>('debit'),
              row.read<double>('credit'),
            ])
        .toList(growable: false),
  };
}

Future<void> _setAccountingActor(
  AppStore store, {
  required String id,
  required Set<AppPermission> permissions,
}) async {
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: id,
      fullName: id,
      username: id,
      roleId: '$id-role',
      passwordHash: '',
      extraPermissions: permissions,
    ),
    currentRole: id,
    permissions: permissions,
    rememberLogin: false,
  );
}

Future<void> _mountAccountingPage(WidgetTester tester, AppStore store) async {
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
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-RPT004-PERM: the cash-flow statement uses accountingView.
  testWidgets(
    'cash-flow statement is denied to reports-only actor and available to accounting reader',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      final cashAccount = await AccountingService.resolveAccountRole('cash');
      final revenueAccount =
          await AccountingService.resolveAccountRole('sales_revenue');
      await AccountingService.createPostedEntry(
        JournalEntryDraft(
          entryDate: DateTime.now(),
          referenceType: 'audit_rpt004_permission',
          referenceId: _referenceId,
          description: _description,
          lines: <JournalLineDraft>[
            JournalLineDraft(accountId: cashAccount, debit: 19, credit: 0),
            JournalLineDraft(accountId: revenueAccount, debit: 0, credit: 19),
          ],
        ),
      );
      final before = await _persistedSourceSnapshot();

      await _setAccountingActor(
        store,
        id: 'm01-w3-rpt004-reports-only',
        permissions: const <AppPermission>{AppPermission.reportsView},
      );
      expect(store.security.canViewAccounting, isFalse);
      await _mountAccountingPage(tester, store);
      final deniedTr =
          AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      expect(find.text(deniedTr.text('no_access_accounting_data')), findsOneWidget);
      expect(find.text(deniedTr.text('cash_flow_statement')), findsNothing);
      expect(await _persistedSourceSnapshot(), before);

      await _setAccountingActor(
        store,
        id: 'm01-w3-rpt004-accounting-reader',
        permissions: const <AppPermission>{AppPermission.accountingView},
      );
      expect(store.security.canViewAccounting, isTrue);
      await _mountAccountingPage(tester, store);
      await tester.tap(find.text('Financial reports').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final readerTr =
          AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      await tester.tap(find.text(readerTr.text('cash_flow_statement')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(readerTr.text('cash_flow_details')), findsOneWidget);
      expect(find.text(_description), findsOneWidget);
      expect(await _persistedSourceSnapshot(), before);
    },
  );
}
