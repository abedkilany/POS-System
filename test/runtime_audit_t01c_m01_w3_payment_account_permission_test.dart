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

  // AUD-T01C-M01-W3-ACC010-PERMISSIONS
  testWidgets(
      'payment account creation control is denied and enabled by accountingManage',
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

    Future<void> openPaymentAccountControl() async {
      await tester.tap(find.text('Accounting operations'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting administration').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
    }

    await store.security.applySessionUser(
      activeUser: actor,
      currentRole: 'M01 W3 payment account viewer',
      permissions: <String>{AppPermission.accountingView},
      rememberLogin: false,
    );
    await mountAccountingPage();
    await openPaymentAccountControl();
    var tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
    var paymentAccountButton = find.ancestor(
      of: find.text(tr.text('payment_account')),
      matching: find.byType(FilledButton),
    );
    expect(paymentAccountButton, findsOneWidget);
    expect(tester.widget<FilledButton>(paymentAccountButton).onPressed, isNull);

    await store.security.applySessionUser(
      activeUser: actor,
      currentRole: 'M01 W3 payment account manager',
      permissions: <String>{
        AppPermission.accountingView,
        AppPermission.accountingManage,
      },
      rememberLogin: false,
    );
    await mountAccountingPage();
    await openPaymentAccountControl();
    tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
    paymentAccountButton = find.ancestor(
      of: find.text(tr.text('payment_account')),
      matching: find.byType(FilledButton),
    );
    expect(paymentAccountButton, findsOneWidget);
    expect(tester.widget<FilledButton>(paymentAccountButton).onPressed,
        isNotNull);
    await tester.tap(paymentAccountButton);
    await tester.pumpAndSettle(const Duration(milliseconds: 100));
    expect(find.text(tr.text('create_payment_account')), findsOneWidget);
    await tester.tap(find.text(tr.text('cancel')));
    await tester.pumpAndSettle(const Duration(milliseconds: 100));

    final rows = await SqliteMigrationManager.database!.customSelect(
      'SELECT COUNT(*) AS n FROM payment_accounts',
    ).getSingle();
    expect(rows.read<int>('n'), 0);
  });
}
