import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;
import 'support/test_business_session_context.dart';

Future<void> _setCashHistoryActor(AppStore store,
    {required bool canReverse}) async {
  final grants = <String>{AppPermission.cashBoxView};
  if (canReverse) grants.add(AppPermission.accountingManage);
  final actorId = canReverse
      ? 'm01-w1-cash-history-manager'
      : 'm01-w1-cash-history-viewer';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-cash-history-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: actorId,
    permissions: grants,
    rememberLogin: false,
  );
}

Future<void> _mountCashPage(WidgetTester tester, AppStore store) async {
  await tester.pumpWidget(MaterialApp(
    locale: const Locale('en'),
    localizationsDelegates: const [
      AppLocalizations.delegate,
      GlobalMaterialLocalizations.delegate,
      GlobalWidgetsLocalizations.delegate,
      GlobalCupertinoLocalizations.delegate,
    ],
    supportedLocales: const [Locale('en'), Locale('ar')],
    home: CashPage(
      key: ValueKey(store.security.activeUser?.id),
      store: store,
    ),
  ));
  await tester.pumpAndSettle(const Duration(milliseconds: 100));
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'cash history exposes reversal to a manager and hides it from a viewer',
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
          VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 50, ?, ?, ?, ?, ?)
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-cash-reversal-location'),
          const Variable<String>('M01-W1-CASH-REVERSAL'),
          const Variable<String>('M01 W1 reversal drawer'),
          const Variable<String>('2042-03-06T10:00:00.000Z'),
          const Variable<String>('2042-03-06T11:00:00.000Z'),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
        ]);
        final deposit = await CashOperationService(
          db,
          authorization: TestBusinessSessionContext(),
        ).deposit(
          cashLocationId: 'm01-w1-cash-reversal-location',
          amount: 12,
          counterpartAccountId: 'acc_owner_capital',
          createdBy: 'M01 W1 fixture actor',
          deviceId: deviceId,
          branchId: branchId,
          storeId: ready.runtime.identity.storeId,
          idempotencyKey: 'm01-w1-cash-history-deposit',
          notes: 'M01 W1 reversal permission fixture',
        );
        final ledger = await db.customSelect(
          'SELECT direction, amount, reference_type, reference_id '
          'FROM cash_ledger_transactions WHERE reference_id = ?',
          variables: <Variable<Object>>[Variable<String>(deposit.id)],
        ).getSingle();
        expect(ledger.read<String>('direction'), 'in');
        expect(ledger.read<double>('amount'), 12);
        expect(ledger.read<String>('reference_type'), 'cash_deposit');
        await _setCashHistoryActor(ready, canReverse: true);
        return ready;
      }))!;

      await _mountCashPage(tester, store);
      expect(store.security.canManageAccounting, isTrue);
      final oldMovements = find.text('All old cash movements');
      expect(oldMovements, findsOneWidget);
      await tester.ensureVisible(oldMovements);
      await tester.tap(oldMovements);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final depositRow = find.text('Cash deposit');
      expect(depositRow, findsOneWidget);
      await tester.tap(depositRow);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Reverse cash movement'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Reverse'), findsOneWidget);
      await tester.tap(find.widgetWithText(TextButton, 'Close'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      await tester.runAsync(() => _setCashHistoryActor(store, canReverse: false));
      await _mountCashPage(tester, store);
      expect(store.security.canViewCashBox, isTrue);
      expect(store.security.canManageAccounting, isFalse);
      final viewerOldMovements = find.text('All old cash movements');
      await tester.ensureVisible(viewerOldMovements);
      await tester.tap(viewerOldMovements);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final viewerDeposit = find.text('Cash deposit');
      expect(viewerDeposit, findsOneWidget);
      await tester.tap(viewerDeposit);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Reverse cash movement'), findsOneWidget);
      expect(find.widgetWithText(TextButton, 'Reverse'), findsNothing);
      expect(find.widgetWithText(TextButton, 'Close'), findsOneWidget);
    },
  );
}
