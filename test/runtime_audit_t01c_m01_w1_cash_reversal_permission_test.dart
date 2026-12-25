import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/cash_ledger_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_history_panel.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'CSH-007 reversal action is hidden from an actor without accounting manage',
    (tester) async {
      final database = SqliteMigrationManager.database!;
      final now = DateTime.now().toUtc().toIso8601String();
      await database.customInsert('''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 50, ?, ?, ?, ?, ?)
        ''', variables: <Variable<Object>>[
        const Variable<String>('m01-w1-reversal-permission-drawer'),
        const Variable<String>('M01-W1-REVERSAL-PERM'),
        const Variable<String>('M01 W1 reversal permission drawer'),
        Variable<String>(now),
        Variable<String>(now),
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(store.runtime.identity.branchId),
        Variable<String>(store.runtime.identity.deviceId),
      ]);
      await database.customInsert('''
        INSERT INTO cash_drawer_sessions
          (id, drawer_no, cash_location_id, opened_at, status,
           opening_balance, expected_cash, store_id, branch_id)
        VALUES (?, ?, ?, ?, 'open', 50, 50, ?, ?)
        ''', variables: <Variable<Object>>[
        const Variable<String>('m01-w1-reversal-permission-session'),
        const Variable<String>('M01-W1-REVERSAL-PERM-SESSION'),
        const Variable<String>('m01-w1-reversal-permission-drawer'),
        Variable<String>(now),
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(store.runtime.identity.branchId),
      ]);
      final original = await CashLedgerService(database).append(
        id: 'm01-w1-reversal-permission-original',
        type: 'receipt_voucher',
        direction: 'in',
        amount: 10,
        cashLocationId: 'm01-w1-reversal-permission-drawer',
        cashDrawerSessionId: 'm01-w1-reversal-permission-session',
        referenceType: 'receipt_voucher',
        referenceId: 'm01-w1-reversal-permission-voucher',
      );
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w1-cash-history-reader',
          fullName: 'M01 W1 cash history reader',
          username: 'm01-w1-cash-history-reader',
          passwordHash: '',
          roleId: 'm01-w1-cash-history-reader-role',
          extraPermissions: <String>{AppPermission.cashBoxView},
        ),
        currentRole: 'M01 W1 cash history reader',
        permissions: const <String>{AppPermission.cashBoxView},
        rememberLogin: false,
      );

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
          body: CashHistoryPanel(
            store: store,
            cashLocationId: 'm01-w1-reversal-permission-drawer',
            currentSessionId: 'm01-w1-reversal-permission-session',
            refreshKey: 0,
          ),
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      expect(store.security.canManageAccounting, isFalse);
      expect(find.text('Reverse cash movement'), findsNothing);
      final rows = await database.customSelect(
        'SELECT id, reversal_of_id FROM cash_ledger_transactions '
        'WHERE id = ? OR reversal_of_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(original.id),
          Variable<String>(original.id),
        ],
      ).get();
      expect(rows, hasLength(1));
      expect(rows.single.read<String>('id'), original.id);
      expect(rows.single.read<String>('reversal_of_id'), isEmpty);
    },
  );
}
