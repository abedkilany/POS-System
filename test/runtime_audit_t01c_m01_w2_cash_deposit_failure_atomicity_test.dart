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
    'AUD-T01C-M01-W2-CSH003-FAILURE-ATOMICITY rejected journal commit leaves cash deposit state unchanged',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm01-w2-deposit-failure-manager',
          fullName: 'M01 W2 deposit failure manager',
          username: 'm01-w2-deposit-failure-manager',
          roleId: 'm01-w2-deposit-failure-manager-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 deposit failure manager',
        permissions: const <AppPermission>{AppPermission.cashBoxManage},
        rememberLogin: false,
      );

      final db = SqliteMigrationManager.database!;
      final identity = store.runtime.identity;
      const drawerId = 'm01-w2-deposit-failure-drawer';
      const sessionId = 'm01-w2-deposit-failure-session';
      const at = '2045-03-10T09:00:00.000Z';
      const openingBalance = 100.0;
      const depositAmount = 25.0;
      await db.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', ?, ?, ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(drawerId),
          const Variable<String>('M01-W2-DEPOSIT-FAILURE'),
          const Variable<String>('M01 W2 Deposit Failure Drawer'),
          const Variable<double>(openingBalance),
          const Variable<String>(at),
          const Variable<String>(at),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
          Variable<String>(identity.deviceId),
        ],
      );
      await db.customInsert(
        '''
        INSERT INTO cash_drawer_sessions
          (id, drawer_no, cash_location_id, opened_at, status,
           opening_balance, expected_cash, store_id, branch_id)
        VALUES (?, ?, ?, ?, 'open', ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(sessionId),
          const Variable<String>('M01-W2-DEPOSIT-FAILURE-SHIFT'),
          const Variable<String>(drawerId),
          const Variable<String>(at),
          const Variable<double>(openingBalance),
          const Variable<double>(openingBalance),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
        ],
      );
      await db.customStatement('''
        CREATE TEMP TRIGGER m01_w2_fail_cash_deposit_journal
        BEFORE INSERT ON journal_entries
        WHEN NEW.reference_type = 'cash_deposit'
        BEGIN SELECT RAISE(ABORT, 'm01-w2 injected deposit journal failure'); END
        ''');

      final counterpart = await db.customSelect('''
        SELECT a.code, a.name, parent.code AS parent_code,
               parent.name AS parent_name
        FROM accounts a
        JOIN accounts parent ON parent.id = a.parent_id
        WHERE a.id = 'acc_owner_capital'
        ''').getSingle();
      final counterpartLabel =
          '${counterpart.read<String>('code')} - ${counterpart.read<String>('name')}';
      final parentLabel =
          '${counterpart.read<String>('parent_code')} - ${counterpart.read<String>('parent_name')}';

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
      await tester.tap(find.byTooltip('More cash operations'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cash deposit').last);
      await tester.pumpAndSettle();

      final parentAccount = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField &&
            widget.decoration.labelText == 'Counterpart account',
      );
      await tester.tap(parentAccount);
      await tester.pumpAndSettle();
      await tester.tap(find.text(parentLabel).last);
      await tester.pumpAndSettle();
      final derivedAccount = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField &&
            widget.decoration.labelText == 'Derived account',
      );
      await tester.tap(derivedAccount);
      await tester.pumpAndSettle();
      await tester.tap(find.text(counterpartLabel).last);
      await tester.pumpAndSettle();
      final amount = find.byWidgetPredicate(
        (widget) =>
            widget is TextField && widget.decoration?.labelText == 'Amount',
      );
      await tester.enterText(amount, depositAmount.toStringAsFixed(0));
      await tester.tap(find.widgetWithText(FilledButton, 'Post'));
      await tester.pumpAndSettle();

      expect(find.textContaining('m01-w2 injected deposit journal failure'),
          findsOneWidget);
      final operationCount = await db.customSelect(
        'SELECT COUNT(*) AS count FROM cash_operations WHERE cash_location_id = ?',
        variables: const <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect(operationCount.read<int>('count'), 0);
      final ledgerCount = await db.customSelect(
        '''
        SELECT COUNT(*) AS count FROM cash_ledger_transactions
        WHERE cash_location_id = ? AND type = 'cash_deposit'
        ''',
        variables: const <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect(ledgerCount.read<int>('count'), 0);
      final journalCount = await db.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries WHERE reference_type = 'cash_deposit'",
      ).getSingle();
      expect(journalCount.read<int>('count'), 0);
      final balance = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect((balance.read<num>('current_balance')).toDouble(), openingBalance);
    },
  );
}
