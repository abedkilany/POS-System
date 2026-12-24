import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setChequeActor(AppStore store, {required bool allowed}) async {
  final grants = allowed
      ? <String>{AppPermission.accountingView, AppPermission.accountingManage}
      : <String>{AppPermission.accountingView};
  final actorId = allowed ? 'm01-w1-cheque-manager' : 'm01-w1-cheque-viewer';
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
    'accounting manager sees cheque bounce while view-only actor is denied',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        await AccountingService.createCheque(
          chequeNo: 'M01-W1-BOUNCE-PERM',
          direction: 'received',
          partyType: 'customer',
          partyId: 'm01-w1-cheque-customer',
          partyName: 'W1 cheque permission customer',
          bankName: 'W1 fixture bank',
          dueDate: DateTime.utc(2026, 6, 15),
          amount: 20,
        );
        await _setChequeActor(ready, allowed: true);
        return ready;
      }))!;

      await _mountAccountingPage(tester, store);
      final administration = find.widgetWithText(Tab, 'Administration');
      expect(administration, findsOneWidget);
      await tester.tap(administration);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      expect(find.text(tr.text('cheques')), findsOneWidget);
      final bounce = find.widgetWithText(TextButton, tr.text('bounce'));
      expect(bounce, findsOneWidget);

      await tester.runAsync(() => _setChequeActor(store, allowed: false));
      await _mountAccountingPage(tester, store);
      final deniedTr =
          AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      final deniedAdministration =
          find.widgetWithText(Tab, 'Administration');
      expect(deniedAdministration, findsOneWidget);
      await tester.tap(deniedAdministration);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(deniedTr.text('cheques')), findsOneWidget);
      expect(find.widgetWithText(TextButton, deniedTr.text('bounce')),
          findsNothing);
      final cheque = await SqliteMigrationManager.database!.customSelect(
        "SELECT status FROM cheques WHERE cheque_no = 'M01-W1-BOUNCE-PERM'",
      ).getSingle();
      expect(cheque.read<String>('status'), 'pending');
    },
  );
}
