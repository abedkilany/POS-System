import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-ACC011-PERMISSIONS
  testWidgets('cheque creation control is denied and enabled by accountingManage',
      (tester) async {
    tester.view.physicalSize = const Size(1400, 1000);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);

    final store = await support.readyPhase5SqliteStore();
    final actor = store.security.activeUser!;

    Future<void> mountAccountingPage() async {
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
        home: Scaffold(body: AccountingPage(store: store)),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }

    Future<void> openChequeControl() async {
      await tester.tap(find.text('Accounting operations'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting administration').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }

    await store.security.applySessionUser(
      activeUser: actor,
      currentRole: 'M01 W3 cheque viewer',
      permissions: <String>{AppPermission.accountingView},
      rememberLogin: false,
    );
    await mountAccountingPage();
    await openChequeControl();
    var tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
    var chequeButton = find.ancestor(
      of: find.text(tr.text('cheque')),
      matching: find.byType(FilledButton),
    );
    expect(chequeButton, findsOneWidget);
    expect(tester.widget<FilledButton>(chequeButton).onPressed, isNull);

    await store.security.applySessionUser(
      activeUser: actor,
      currentRole: 'M01 W3 cheque manager',
      permissions: <String>{
        AppPermission.accountingView,
        AppPermission.accountingManage,
      },
      rememberLogin: false,
    );
    await mountAccountingPage();
    await openChequeControl();
    tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
    chequeButton = find.ancestor(
      of: find.text(tr.text('cheque')),
      matching: find.byType(FilledButton),
    );
    expect(chequeButton, findsOneWidget);
    expect(tester.widget<FilledButton>(chequeButton).onPressed, isNotNull);

    final rows = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM cheques',
    ).getSingle();
    expect(rows.read<int>('n'), 0);
  });
}
