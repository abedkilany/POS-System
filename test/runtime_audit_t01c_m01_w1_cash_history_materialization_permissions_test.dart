import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/app.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setCashHistoryActor(AppStore store, {required bool allowed}) async {
  final grants = allowed ? <String>{AppPermission.cashBoxView} : <String>{};
  final actorId = allowed
      ? 'm01-w1-aux071-cash-history-viewer'
      : 'm01-w1-aux071-cash-history-denied';
  await store.security.applySessionUser(
    activeUser: AppUser(
      id: actorId,
      fullName: actorId,
      username: actorId,
      roleId: 'm01-w1-aux071-cash-history-role',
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

Future<int> _legacyLedgerRows() async {
  final result = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS row_count FROM cash_ledger_transactions '
    "WHERE reference_id = 'm01-w1-aux071-legacy-account-transaction'",
  ).getSingle();
  return result.read<int>('row_count');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'cash history access gate prevents legacy ledger materialization for a denied actor',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = (await tester.runAsync(() async {
        final ready = await support.readyPhase5SqliteStore();
        final db = SqliteMigrationManager.database!;
        final now = DateTime.now().toUtc().toIso8601String();
        final deviceId = ready.runtime.identity.deviceId;
        final branchId = ready.runtime.identity.branchId;
        await db.customInsert('''
          INSERT INTO cash_locations
            (id, code, name, type, account_id, current_balance, created_at,
             updated_at, store_id, branch_id, device_id)
          VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 40, ?, ?, ?, ?, ?)
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-aux071-location'),
          const Variable<String>('M01-W1-AUX071'),
          const Variable<String>('M01 W1 AUX071 drawer'),
          Variable<String>(now),
          Variable<String>(now),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
        ]);
        await db.customInsert('''
          INSERT INTO account_transactions
            (id, entity_type, created_at, updated_at, deleted_at, device_id,
             sync_status, store_id, branch_id, version,
             last_modified_by_device_id, sort_index, account_type, account_id,
             account_name, transaction_date, transaction_type, reference_id,
             reference_no, debit, credit, currency, payment_method, note)
          VALUES (?, 'account_transaction', ?, ?, '', ?, 'synced', ?, ?, 1,
             ?, 1, 'customer', 'm01-w1-aux071-customer', 'M01 W1 customer',
             ?, 'paymentReceived', 'm01-w1-aux071-legacy-account-transaction',
             'M01-W1-AUX071-LEGACY', 0, 9.99, 'USD', 'Cash', 'legacy receipt')
          ''', variables: <Variable<Object>>[
          const Variable<String>('m01-w1-aux071-source-row'),
          Variable<String>(now),
          Variable<String>(now),
          Variable<String>(deviceId),
          Variable<String>(ready.runtime.identity.storeId),
          Variable<String>(branchId),
          Variable<String>(deviceId),
          Variable<String>(now),
        ]);
        await _setCashHistoryActor(ready, allowed: false);
        return ready;
      }))!;

      await _mountMainShell(tester, store);
      expect(store.security.canViewCashBox, isFalse);
      expect(find.byType(CashPage), findsNothing);
      expect(await tester.runAsync(_legacyLedgerRows), 0);

      await tester.runAsync(() => _setCashHistoryActor(store, allowed: true));
      await _mountMainShell(tester, store);
      expect(store.security.canViewCashBox, isTrue);
      final tr = AppLocalizations.of(tester.element(find.byType(MainShell)));
      final cashBox = find.text(tr.text('cash_box'));
      expect(cashBox, findsOneWidget);
      await tester.tap(cashBox);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.byType(CashPage), findsOneWidget);
      expect(await tester.runAsync(_legacyLedgerRows), 1);

      final persisted = await tester.runAsync(() async =>
          SqliteMigrationManager.database!.customSelect('''
            SELECT clt.amount, clt.direction, clt.reference_id,
                   cl.current_balance
            FROM cash_ledger_transactions clt
            JOIN cash_locations cl ON cl.id = clt.cash_location_id
            WHERE clt.reference_id =
              'm01-w1-aux071-legacy-account-transaction'
          ''').getSingle());
      expect(persisted, isNotNull);
      expect(persisted!.read<double>('amount'), 9.99);
      expect(persisted.read<String>('direction'), 'in');
      expect(
        persisted.read<String>('reference_id'),
        'm01-w1-aux071-legacy-account-transaction',
      );
      expect(persisted.read<double>('current_balance'), 40);
    },
  );
}
