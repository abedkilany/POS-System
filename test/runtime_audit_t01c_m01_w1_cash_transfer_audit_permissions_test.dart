import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setTransferAuditActor(AppStore store,
    {required bool allowed}) async {
  final grants = allowed ? <String>{AppPermission.accountingView} : <String>{};
  final actorId = allowed
      ? 'm01-w1-transfer-audit-viewer'
      : 'm01-w1-transfer-audit-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-transfer-audit-role',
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
    'accounting view grant opens cash transfer audit and restricted actor is denied',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await _setTransferAuditActor(ready, allowed: true);
        return ready;
      }))!;

      await _mountAccountingPage(tester, store);
      expect(store.security.canViewAccounting, isTrue);
      final administration = find.widgetWithText(Tab, 'Administration');
      expect(administration, findsOneWidget);
      await tester.tap(administration);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final auditSection = find.text('Cash transfer audit report');
      expect(auditSection, findsOneWidget);

      await tester.runAsync(() => _setTransferAuditActor(store, allowed: false));
      await _mountAccountingPage(tester, store);
      expect(store.security.canViewAccounting, isFalse);
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      expect(find.text(tr.text('no_access_accounting_data')), findsOneWidget);
      expect(find.widgetWithText(Tab, 'Administration'), findsNothing);
      expect(find.text('Cash transfer audit report'), findsNothing);
    },
  );
}
