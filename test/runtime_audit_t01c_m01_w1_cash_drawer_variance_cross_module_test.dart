import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/accounting/accounting_page.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W1-RPT011-CROSS accounting report matches independently persisted closed drawer variance',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      const drawerCode = 'M01-W1-RPT011-DRAWER';
      const drawerName = 'M01 W1 RPT011 variance drawer';
      const drawerNo = 'M01-W1-RPT011-SHIFT';
      final storeId = store.runtime.identity.storeId;
      final branchId = store.runtime.identity.branchId;
      final deviceId = store.runtime.identity.deviceId;

      await AccountingService.createCashLocation(
        name: drawerName,
        type: 'cash_drawer',
        code: drawerCode,
        accountId: 'acc_cash',
        storeId: storeId,
        branchId: branchId,
        deviceId: deviceId,
      );
      final database = SqliteMigrationManager.database!;
      final location = await database.customSelect(
        'SELECT id FROM cash_locations WHERE code = ? AND deleted_at = \'\'',
        variables: const <Variable<Object>>[
          Variable<String>(drawerCode),
        ],
      ).getSingle();
      final locationId = location.read<String>('id');

      await AccountingService.openCashDrawer(
        authorization: store,
        drawerNo: drawerNo,
        openingBalance: 100,
        cashLocationId: locationId,
        openedBy: 'M01 W1 report fixture',
        storeId: storeId,
        branchId: branchId,
        deviceId: deviceId,
      );
      final openSession = await database.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id = ? AND status = 'open'",
        variables: <Variable<Object>>[Variable<String>(locationId)],
      ).getSingle();
      final sessionId = openSession.read<String>('id');
      await AccountingService.closeCashDrawer(
        authorization: store,
        sessionId: sessionId,
        countedCash: 93,
        closedBy: 'M01 W1 report fixture',
      );

      final persistedSession = await database.customSelect(
        '''
        SELECT id, drawer_no, cash_location_id, expected_cash, counted_cash,
               difference, status, store_id, branch_id
        FROM cash_drawer_sessions WHERE id = ?
        ''',
        variables: <Variable<Object>>[Variable<String>(sessionId)],
      ).getSingle();
      expect(persistedSession.read<String>('status'), 'closed');
      expect(persistedSession.read<String>('store_id'), storeId);
      expect(persistedSession.read<String>('branch_id'), branchId);
      expect(persistedSession.read<double>('expected_cash'), 100);
      expect(persistedSession.read<double>('counted_cash'), 93);
      expect(persistedSession.read<double>('difference'), -7);

      final reportRows = await AccountingService.listCashDrawerVarianceReport();
      final report = reportRows.singleWhere((row) => row.id == sessionId);
      expect(report.name, drawerNo);
      expect(report.status, 'closed');
      expect(report.type, 'shortage');
      expect(report.accountName, drawerName);
      expect(report.debit, 100);
      expect(report.credit, 93);
      expect(report.balance, -7);

      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: AccountingPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.text('Accounting operations').first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final tr = AppLocalizations.of(tester.element(find.byType(AccountingPage)));
      final varianceSection = find.text(tr.text('cash_drawer_variance_report'));
      await tester.ensureVisible(varianceSection);
      await tester.tap(varianceSection.first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text(drawerNo), findsOneWidget);
    },
  );
}
