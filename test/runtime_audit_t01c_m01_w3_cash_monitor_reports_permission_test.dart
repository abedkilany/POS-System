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

Future<void> _setActor(AppStore store, {required bool canViewAccounting}) async {
  final permissions = canViewAccounting
      ? <String>{AppPermission.accountingView}
      : <String>{};
  final id = canViewAccounting ? 'm01-w3-rpt021-reader' : 'm01-w3-rpt021-viewer';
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

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-RPT021-PERMISSIONS
  // AUD-T01C-M01-W3-RPT022-PERMISSIONS
  // AUD-T01C-M01-W3-RPT011-PERMISSIONS
  // AUD-T01C-M01-W3-RPT010-PERMISSIONS
  // AUD-T01C-M01-W3-RPT014-PERMISSIONS
  testWidgets(
    'accounting reader can view cash monitoring and open drawer reports',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await AccountingService.createCashLocation(
        name: 'M01 W3 report permission drawer',
        type: 'cash_drawer',
        code: 'M01-W3-RPT021-DRAWER',
        isDefault: false,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        createdBy: 'M01 W3 report permission fixture',
      );
      final location = await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'M01-W3-RPT021-DRAWER' "
        "AND deleted_at = ''",
      ).getSingle();
      await AccountingService.openCashDrawer(
        authorization: store,
        drawerNo: 'M01 W3 report permission drawer',
        openingBalance: 45,
        cashLocationId: location.read<String>('id'),
        openedBy: 'M01 W3 report permission fixture',
        openedByUserId: store.security.activeUser!.id,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: store.sync.deviceId,
      );
      await AccountingService.createCashLocation(
        name: 'M01 W3 variance report drawer',
        type: 'cash_drawer',
        code: 'M01-W3-RPT011-DRAWER',
        isDefault: false,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        createdBy: 'M01 W3 variance report fixture',
      );
      final varianceLocation =
          await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'M01-W3-RPT011-DRAWER' "
        "AND deleted_at = ''",
      ).getSingle();
      await AccountingService.openCashDrawer(
        authorization: store,
        drawerNo: 'M01 W3 variance report drawer',
        openingBalance: 30,
        cashLocationId: varianceLocation.read<String>('id'),
        openedBy: 'M01 W3 variance report fixture',
        openedByUserId: store.security.activeUser!.id,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: store.sync.deviceId,
      );
      final varianceSession =
          await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM cash_drawer_sessions "
        "WHERE drawer_no = 'M01 W3 variance report drawer' AND status = 'open'",
      ).getSingle();
      await AccountingService.closeCashDrawer(
        authorization: store,
        sessionId: varianceSession.read<String>('id'),
        countedCash: 25,
        closedBy: 'M01 W3 variance report fixture',
        closedByUserId: store.security.activeUser!.id,
      );

      await _setActor(store, canViewAccounting: false);
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final deniedTr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      expect(find.text(deniedTr.text('no_access_accounting_data')), findsOneWidget);
      expect(find.text(deniedTr.text('cash_monitoring')), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.runAsync(() => _setActor(store, canViewAccounting: true));
      await tester.pumpWidget(_page(store));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting operations'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting administration').last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final tr = AppLocalizations.of(
        tester.element(find.byType(AccountingPage)),
      );
      final monitorHeading = find.text(tr.text('cash_monitoring'));
      expect(monitorHeading, findsOneWidget);
      final monitorSection = find.ancestor(
        of: monitorHeading,
        matching: find.byType(ExpansionTile),
      );
      await tester.ensureVisible(monitorHeading);
      await tester.tap(monitorHeading);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.descendant(
          of: monitorSection,
          matching: find.text('M01 W3 report permission drawer'),
        ),
        findsOneWidget,
      );

      final drawersHeading = find.text(tr.text('open_cash_drawers_report'));
      expect(drawersHeading, findsOneWidget);
      final drawersSection = find.ancestor(
        of: drawersHeading,
        matching: find.byType(ExpansionTile),
      );
      await tester.ensureVisible(drawersHeading);
      await tester.tap(drawersHeading);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.descendant(
          of: drawersSection,
          matching: find.text('M01 W3 report permission drawer'),
        ),
        findsOneWidget,
      );

      final varianceHeading = find.text(tr.text('cash_drawer_variance_report'));
      expect(varianceHeading, findsOneWidget);
      final varianceSection = find.ancestor(
        of: varianceHeading,
        matching: find.byType(ExpansionTile),
      );
      await tester.ensureVisible(varianceHeading);
      await tester.tap(varianceHeading);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(
        find.descendant(
          of: varianceSection,
          matching: find.text('M01 W3 variance report drawer'),
        ),
        findsOneWidget,
      );

      final cashBankRows = await tester.runAsync(
        () => AccountingService.cashBankMovementReport(),
      );
      await tester.tap(find.text('Cash & banks'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('cash_bank')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      if (cashBankRows!.isEmpty) {
        expect(
          find.text(tr.text('no_cash_or_bank_movements_found')),
          findsOneWidget,
        );
      } else {
        expect(
          find.textContaining(cashBankRows.first.accountCode),
          findsOneWidget,
        );
      }

      await tester.tap(find.text('Financial reports').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text(tr.text('inventory')).last);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final manufacturingCostHeading = find.text('Manufacturing order cost');
      expect(manufacturingCostHeading, findsOneWidget);
      await tester.tap(manufacturingCostHeading);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('No data'), findsOneWidget);
      expect(tester.takeException(), isNull);
    },
  );
}
