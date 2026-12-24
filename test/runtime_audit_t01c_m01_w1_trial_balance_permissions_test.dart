import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setAccountingViewer(AppStore store, {required bool allowed}) async {
  final grants = allowed ? <String>{AppPermission.accountingView} : <String>{};
  final actorId = allowed ? 'm01-w1-trial-balance-viewer' : 'm01-w1-trial-balance-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-trial-balance-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: 'M01 W1 trial balance fixture',
    permissions: grants,
    rememberLogin: false,
  );
}

Future<void> _mountAccountingPage(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en'), Locale('ar')],
    home: Scaffold(
      body: AccountingPage(
        key: ValueKey(store.security.activeUser?.id),
        store: store,
      ),
    ),
  ));
  await tester.pumpAndSettle();
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'accounting view grant opens trial balance and a denied actor cannot access it',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await _setAccountingViewer(ready, allowed: true);
        return ready;
      }))!;

      await _mountAccountingPage(tester, store);
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      final reportsTab = find.widgetWithText(Tab, 'Financial reports');
      expect(reportsTab, findsOneWidget);
      await tester.tap(reportsTab);
      await tester.pumpAndSettle();
      final trialBalanceTab = find.widgetWithText(Tab, tr.text('trial_balance'));
      expect(trialBalanceTab, findsOneWidget);
      await tester.tap(trialBalanceTab);
      await tester.pumpAndSettle();
      expect(find.text(tr.text('trial_balance')), findsWidgets);
      expect(store.security.canViewAccounting, isTrue);
      expect(store.security.canManageAccounting, isFalse);

      await tester.runAsync(() => _setAccountingViewer(store, allowed: false));
      await _mountAccountingPage(tester, store);
      final deniedTr =
          AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      expect(store.security.canViewAccounting, isFalse);
      expect(find.text(deniedTr.text('no_access_accounting_data')), findsOneWidget);
      expect(find.widgetWithText(Tab, 'Financial reports'), findsNothing);
    },
  );

  testWidgets(
    'accounting view grant opens general ledger and a denied actor cannot access it',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await _setAccountingViewer(ready, allowed: true);
        return ready;
      }))!;

      await _mountAccountingPage(tester, store);
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      final generalLedgerTab =
          find.widgetWithText(Tab, tr.text('general_ledger'));
      expect(generalLedgerTab, findsOneWidget);
      await tester.tap(generalLedgerTab);
      await tester.pumpAndSettle();
      expect(find.text(tr.text('general_ledger')), findsWidgets);
      expect(store.security.canViewAccounting, isTrue);
      expect(store.security.canManageAccounting, isFalse);

      await tester.runAsync(() => _setAccountingViewer(store, allowed: false));
      await _mountAccountingPage(tester, store);
      final deniedTr =
          AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      expect(store.security.canViewAccounting, isFalse);
      expect(find.text(deniedTr.text('no_access_accounting_data')), findsOneWidget);
      expect(find.widgetWithText(Tab, deniedTr.text('general_ledger')),
          findsNothing);
    },
  );

}
