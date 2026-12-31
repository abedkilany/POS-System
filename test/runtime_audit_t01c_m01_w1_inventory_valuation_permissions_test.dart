import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setInventoryValuationActor(AppStore store,
    {required bool allowed}) async {
  final grants = allowed ? <String>{AppPermission.accountingView} : <String>{};
  final actorId = allowed
      ? 'm01-w1-inventory-valuation-viewer'
      : 'm01-w1-inventory-valuation-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-inventory-valuation-role',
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
    'accounting view grant opens inventory valuation and restricted actor is denied',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await _setInventoryValuationActor(ready, allowed: true);
        return ready;
      }))!;

      await _mountAccountingPage(tester, store);
      expect(store.security.canViewAccounting, isTrue);
      final reportsTab = find.widgetWithText(Tab, 'Financial reports');
      expect(reportsTab, findsOneWidget);
      await tester.tap(reportsTab);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      final inventoryTab = find.widgetWithText(Tab, tr.text('inventory'));
      expect(inventoryTab, findsOneWidget);
      await tester.tap(inventoryTab);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Inventory valuation'), findsOneWidget);

      await tester.runAsync(
          () => _setInventoryValuationActor(store, allowed: false));
      await _mountAccountingPage(tester, store);
      expect(store.security.canViewAccounting, isFalse);
      final deniedTr =
          AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      expect(find.text(deniedTr.text('no_access_accounting_data')),
          findsOneWidget);
      expect(find.widgetWithText(Tab, 'Financial reports'), findsNothing);
      expect(find.text('Inventory valuation'), findsNothing);
    },
  );
}
