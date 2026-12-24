import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setCustomerAgingActor(AppStore store,
    {required bool allowed}) async {
  final grants = allowed ? <String>{AppPermission.accountingView} : <String>{};
  final actorId = allowed
      ? 'm01-w1-customer-aging-viewer'
      : 'm01-w1-customer-aging-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-customer-aging-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: actorId,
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
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'accounting view grant opens customer aging and a restricted actor is denied',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await _setCustomerAgingActor(ready, allowed: true);
        return ready;
      }))!;

      await _mountAccountingPage(tester, store);
      expect(store.security.canViewAccounting, isTrue);
      final agingReports = find.widgetWithText(Tab, 'Aging reports');
      expect(agingReports, findsOneWidget);
      await tester.tap(agingReports);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Customer aging'), findsOneWidget);
      expect(find.text('Supplier aging'), findsOneWidget);

      await tester.runAsync(
          () => _setCustomerAgingActor(store, allowed: false));
      await _mountAccountingPage(tester, store);
      expect(store.security.canViewAccounting, isFalse);
      final tr =
          AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      expect(find.text(tr.text('no_access_accounting_data')), findsOneWidget);
      expect(find.widgetWithText(Tab, 'Aging reports'), findsNothing);
      expect(find.text('Customer aging'), findsNothing);
    },
  );
}
