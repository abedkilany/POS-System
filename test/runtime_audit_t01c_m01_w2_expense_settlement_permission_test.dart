import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-EXP008-PERMISSION cash manager without expense access cannot disburse expense',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const actorId = 'm01-w2-cash-only-manager';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 cash-only manager',
          username: actorId,
          roleId: 'm01-w2-cash-only-manager-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 cash-only manager',
        permissions: const <AppPermission>{AppPermission.cashBoxManage},
        rememberLogin: false,
      );
      final identity = store.runtime.identity;
      const drawerId = 'm01-w2-expense-permission-drawer';
      const at = '2045-03-15T12:00:00.000Z';
      await SqliteMigrationManager.database!.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 100, ?, ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(drawerId),
          const Variable<String>('M01-W2-EXPENSE-PERMISSION'),
          const Variable<String>('M01 W2 Expense Permission Drawer'),
          const Variable<String>(at),
          const Variable<String>(at),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
          Variable<String>(identity.deviceId),
        ],
      );
      await SqliteMigrationManager.database!.customInsert(
        '''
        INSERT INTO cash_drawer_sessions
          (id, drawer_no, cash_location_id, opened_at, status,
           opening_balance, expected_cash, store_id, branch_id)
        VALUES ('m01-w2-expense-permission-session',
                'M01-W2-EXPENSE-PERMISSION-SHIFT', ?, ?, 'open', 100, 100, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(drawerId),
          const Variable<String>(at),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
        ],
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
        home: CashPage(store: store),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(store.security.canManageCashBox, isTrue);
      expect(store.security.canManageExpenses, isFalse);
      final expenseAction = find.widgetWithText(OutlinedButton, 'Expenses');
      expect(expenseAction, findsOneWidget);
      expect(tester.widget<OutlinedButton>(expenseAction).onPressed, isNull);
      final operations = await SqliteMigrationManager.database!.customSelect(
        'SELECT COUNT(*) AS count FROM cash_operations WHERE cash_location_id = ?',
        variables: const <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect(operations.read<int>('count'), 0);
    },
  );
}
