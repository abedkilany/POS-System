import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/utils/currency_utils.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setCashSummaryActor(AppStore store,
    {required bool allowed}) async {
  final grants = allowed ? <String>{AppPermission.cashBoxView} : <String>{};
  final actorId = allowed
      ? 'm01-w1-cash-summary-viewer'
      : 'm01-w1-cash-summary-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-cash-summary-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: actorId,
    permissions: grants,
    rememberLogin: false,
  );
}

Future<void> _mountMainShell(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en'), Locale('ar')],
    home: MainShell(
      onLocaleChanged: (_) {},
      onThemeModeChanged: (_) {},
      themeMode: ThemeMode.light,
      store: store,
    ),
  ));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'cash view actor sees persisted shift summary and restricted actor cannot reach it',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        final db = SqliteMigrationManager.database!;
        final deviceId = ready.runtime.identity.deviceId;
        final branchId = ready.runtime.identity.branchId;
        await db.customInsert('''
          INSERT INTO cash_locations
            (id, code, name, type, account_id, current_balance, created_at,
             updated_at, store_id, branch_id, device_id)
          VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 87, ?, ?, ?, ?, ?)
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-cash-summary-location'),
          const Variable<String>('M01-W1-CASH-SUMMARY'),
          const Variable<String>('M01 W1 summary drawer'),
          const Variable<String>('2042-03-06T10:00:00.000Z'),
          const Variable<String>('2042-03-06T11:00:00.000Z'),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
        ]);
        await db.customInsert('''
          INSERT INTO cash_drawer_sessions
            (id, drawer_no, cash_location_id, opened_at, status,
             opening_balance, expected_cash, opened_by, store_id, branch_id)
          VALUES (?, ?, ?, ?, 'open', 75, 75, 'M01 W1 cashier', ?, ?)
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-cash-summary-session'),
          const Variable<String>('M01-W1-CASH-SHIFT'),
          const Variable<String>('m01-w1-cash-summary-location'),
          const Variable<String>('2042-03-06T10:00:00.000Z'),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
        ]);
        await db.customInsert('''
          INSERT INTO cash_ledger_transactions
            (id, type, direction, amount, cash_location_id,
             cash_drawer_session_id, occurred_at, created_at, updated_at)
          VALUES (?, 'receipt', 'in', 12, ?, ?, ?, ?, ?)
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-cash-summary-ledger-row'),
          const Variable<String>('m01-w1-cash-summary-location'),
          const Variable<String>('m01-w1-cash-summary-session'),
          const Variable<String>('2042-03-06T10:30:00.000Z'),
          const Variable<String>('2042-03-06T10:30:00.000Z'),
          const Variable<String>('2042-03-06T10:30:00.000Z'),
        ]);
        await _setCashSummaryActor(ready, allowed: true);
        return ready;
      }))!;

      final persisted = await SqliteMigrationManager.database!.customSelect(
        'SELECT cl.device_id, cl.current_balance, cds.opening_balance, '
        'clt.direction, clt.amount, clt.cash_drawer_session_id '
        'FROM cash_locations cl '
        'JOIN cash_drawer_sessions cds ON cds.cash_location_id = cl.id '
        'JOIN cash_ledger_transactions clt ON clt.cash_drawer_session_id = cds.id '
        'WHERE cl.id = ? AND cds.id = ? AND clt.id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-cash-summary-location'),
          Variable<String>('m01-w1-cash-summary-session'),
          Variable<String>('m01-w1-cash-summary-ledger-row'),
        ],
      ).getSingle();
      expect(persisted.read<double>('current_balance'), 87);
      expect(persisted.read<double>('opening_balance'), 75);
      expect(persisted.read<String>('direction'), 'in');
      expect(persisted.read<double>('amount'), 12);
      expect(persisted.read<String>('cash_drawer_session_id'),
          'm01-w1-cash-summary-session');

      await _mountMainShell(tester, store);
      expect(store.security.canViewCashBox, isTrue);
      expect(find.byType(CashPage), findsOneWidget);
      expect(find.text('Current balance'), findsOneWidget);
      expect(find.text('Opening balance'), findsOneWidget);
      expect(find.text('Expected balance'), findsOneWidget);
      expect(find.text('Shift net'), findsOneWidget);
      expect(
          find.text(formatUsdReferenceAmount(87, store.runtime.profile)),
          findsNWidgets(2));
      expect(find.text(formatUsdReferenceAmount(75, store.runtime.profile)),
          findsOneWidget);
      expect(find.text(formatUsdReferenceAmount(12, store.runtime.profile)),
          findsOneWidget);

      await tester.runAsync(() => _setCashSummaryActor(store, allowed: false));
      await _mountMainShell(tester, store);
      expect(store.security.canViewCashBox, isFalse);
      expect(find.byType(CashPage), findsNothing);
      expect(find.text('Current balance'), findsNothing);
    },
  );

  testWidgets(
    'cash summary uses empty markers without a current drawer or open session',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final store = await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        final db = SqliteMigrationManager.database!;
        await db.customStatement('DELETE FROM cash_ledger_transactions');
        await db.customStatement('DELETE FROM cash_drawer_sessions');
        await db.customStatement(
            "DELETE FROM cash_locations WHERE type = 'cash_drawer'");
        await _setCashSummaryActor(ready, allowed: true);
        return ready;
      });
      expect(store, isNotNull);

      await _mountMainShell(tester, store!);
      expect(store.security.canViewCashBox, isTrue);
      expect(find.byType(CashPage), findsOneWidget);
      expect(find.text('Current balance'), findsOneWidget);
      expect(find.text('Opening balance'), findsOneWidget);
      expect(find.text('Expected balance'), findsOneWidget);
      expect(find.text('Shift net'), findsOneWidget);
      expect(find.text('—'), findsNWidgets(4));
    },
  );
}
