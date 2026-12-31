import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setDepreciationActor(AppStore store,
    {required bool allowed}) async {
  final grants = allowed
      ? <String>{AppPermission.accountingView, AppPermission.accountingManage}
      : <String>{AppPermission.accountingView};
  final actorId = allowed
      ? 'm01-w1-depreciation-manager'
      : 'm01-w1-depreciation-viewer';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: '$actorId-role',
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
    'accounting manager sees per-asset depreciation while viewer is denied',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        final assetAccount = await AccountingService.createAccount(
          code: 'W1-DEP-PERM-ACCOUNT',
          name: 'W1 depreciation permission asset account',
          type: 'asset',
          normalBalance: 'debit',
          subtype: 'fixed_equipment',
        );
        await AccountingService.createFixedAsset(
          code: 'W1-DEP-PERM-ASSET',
          name: 'W1 depreciation permission asset',
          category: 'equipment',
          acquisitionDate: DateTime.utc(2026, 1, 1),
          purchaseValue: 120,
          usefulLifeMonths: 12,
          assetAccountId: assetAccount.id,
          paymentAccountId: 'acc_cash',
          storeId: 'm01-w1-depreciation-permission-store',
          branchId: 'm01-w1-depreciation-permission-branch',
        );
        await _setDepreciationActor(ready, allowed: true);
        return ready;
      }))!;

      await _mountAccountingPage(tester, store);
      final administration = find.widgetWithText(Tab, 'Administration');
      expect(administration, findsOneWidget);
      await tester.tap(administration);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      expect(find.text(tr.text('fixed_assets')), findsOneWidget);
      expect(find.widgetWithText(TextButton, tr.text('depreciate')),
          findsOneWidget);

      await tester.runAsync(() => _setDepreciationActor(store, allowed: false));
      await _mountAccountingPage(tester, store);
      final deniedAdministration =
          find.widgetWithText(Tab, 'Administration');
      expect(deniedAdministration, findsOneWidget);
      await tester.tap(deniedAdministration);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final deniedTr =
          AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      expect(find.text(deniedTr.text('fixed_assets')), findsOneWidget);
      expect(find.widgetWithText(TextButton, deniedTr.text('depreciate')),
          findsNothing);
    },
  );
}
