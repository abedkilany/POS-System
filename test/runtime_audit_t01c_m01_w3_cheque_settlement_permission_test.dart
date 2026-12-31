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

Future<void> _setActor(AppStore store, {required bool canManage}) async {
  final permissions = <String>{AppPermission.accountingView};
  if (canManage) permissions.add(AppPermission.accountingManage);
  final id = canManage ? 'm01-w3-acc012-manager' : 'm01-w3-acc012-viewer';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: id,
      fullName: id,
      username: id,
      roleId: id,
      passwordHash: '',
      extraPermissions: permissions,
    ),
    currentRole: id,
    permissions: permissions,
    rememberLogin: false,
  );
}

Widget _page(AppStore store) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const <LocalizationsDelegate<dynamic>>[
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const <Locale>[Locale('en'), Locale('ar')],
      home: AccountingPage(store: store),
    );

Future<void> _openChequeSection(WidgetTester tester, AppLocalizations tr) async {
  await tester.tap(find.text('Accounting operations'));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  await tester.tap(find.text('Accounting administration').last);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
  final chequesHeading = find.text(tr.text('cheques'));
  await tester.ensureVisible(chequesHeading);
  await tester.tap(chequesHeading);
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-ACC012-PERMISSIONS
  testWidgets(
    'cheque settlement is available only to accounting managers',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await AccountingService.createCheque(
        chequeNo: 'M01-W3-ACC012-PERM',
        direction: 'received',
        partyType: 'customer',
        partyId: 'm01-w3-acc012-customer',
        partyName: 'M01 W3 cheque settlement customer',
        bankName: 'Audit Bank',
        dueDate: DateTime.utc(2030, 6, 15),
        amount: 18.75,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
      );

      await _setActor(store, canManage: false);
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      var tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      await _openChequeSection(tester, tr);
      expect(find.text('M01-W3-ACC012-PERM'), findsOneWidget);
      expect(find.text(tr.text('clear')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => _setActor(store, canManage: true));
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      await _openChequeSection(tester, tr);
      final clearAction = find.text(tr.text('clear'));
      expect(clearAction, findsOneWidget);
      await tester.tap(clearAction);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('clear')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final persisted = await SqliteMigrationManager.database!.customSelect(
        "SELECT status, amount FROM cheques WHERE cheque_no = 'M01-W3-ACC012-PERM'",
      ).getSingle();
      expect(persisted.read<String>('status'), 'cleared');
      expect(persisted.read<double>('amount'), 18.75);
      expect(tester.takeException(), isNull);
    },
  );
}
