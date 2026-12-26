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

  // AUD-T01C-M01-W2-CSH003-CROSS
  testWidgets(
    'AUD-T01C-M01-W2-CSH003-NORMAL cash deposit owner action posts balance ledger and journal',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const actorId = 'm01-w2-cash-deposit-manager';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 cash deposit manager',
          username: actorId,
          roleId: 'm01-w2-cash-deposit-manager-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 cash deposit manager',
        permissions: const <AppPermission>{AppPermission.cashBoxManage},
        rememberLogin: false,
      );

      final identity = store.runtime.identity;
      const drawerId = 'm01-w2-cash-deposit-drawer';
      const sessionId = 'm01-w2-cash-deposit-session';
      const at = '2045-03-10T09:00:00.000Z';
      const openingBalance = 100.0;
      const depositAmount = 25.0;
      const expectedBalance = openingBalance + depositAmount;
      await SqliteMigrationManager.database!.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', ?, ?, ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(drawerId),
          const Variable<String>('M01-W2-DEPOSIT'),
          const Variable<String>('M01 W2 Deposit Drawer'),
          const Variable<double>(openingBalance),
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
        VALUES (?, ?, ?, ?, 'open', ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(sessionId),
          const Variable<String>('M01-W2-DEPOSIT-SHIFT'),
          const Variable<String>(drawerId),
          const Variable<String>(at),
          const Variable<double>(openingBalance),
          const Variable<double>(openingBalance),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
        ],
      );

      final counterpart = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT a.code, a.name, parent.code AS parent_code,
               parent.name AS parent_name
        FROM accounts a
        JOIN accounts parent ON parent.id = a.parent_id
        WHERE a.id = 'acc_owner_capital'
        ''',
      ).getSingle();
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
      expect(store.security.canManageCashBox, isTrue);

      await tester.tap(find.byTooltip('More cash operations'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cash deposit').last);
      await tester.pumpAndSettle();
      expect(find.text('Cash deposit'), findsOneWidget);

      final parentAccount = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField &&
            widget.decoration.labelText == 'Counterpart account',
      );
      expect(parentAccount, findsOneWidget);
      await tester.tap(parentAccount);
      await tester.pumpAndSettle();
      await tester.tap(find.text(parentLabel).last);
      await tester.pumpAndSettle();
      final derivedAccount = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField &&
            widget.decoration.labelText == 'Derived account',
      );
      expect(derivedAccount, findsOneWidget);
      await tester.tap(derivedAccount);
      await tester.pumpAndSettle();
      await tester.tap(find.text(counterpartLabel).last);
      await tester.pumpAndSettle();

      final amount = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Amount',
      );
      expect(amount, findsOneWidget);
      await tester.enterText(amount, depositAmount.toStringAsFixed(0));
      await tester.tap(find.widgetWithText(FilledButton, 'Post'));
      await tester.pumpAndSettle();

      final operation = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT id, amount, status FROM cash_operations
        WHERE idempotency_key LIKE 'cash-ui-cash_deposit-%'
          AND cash_location_id = ?
        ''',
        variables: const [Variable<String>(drawerId)],
      ).getSingle();
      final operationId = operation.read<String>('id');
      expect((operation.read<num>('amount')).toDouble(), depositAmount);
      expect(operation.read<String>('status'), 'posted');
      final balance = await SqliteMigrationManager.database!.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const [Variable<String>(drawerId)],
      ).getSingle();
      expect((balance.read<num>('current_balance')).toDouble(), expectedBalance);
      final ledger = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT direction, amount, reference_id FROM cash_ledger_transactions
        WHERE type = 'cash_deposit' AND reference_id = ?
        ''',
        variables: <Variable<Object>>[Variable<String>(operationId)],
      ).getSingle();
      expect(ledger.read<String>('direction'), 'in');
      expect((ledger.read<num>('amount')).toDouble(), depositAmount);
      expect(ledger.read<String>('reference_id'), operationId);
      final journal = await SqliteMigrationManager.database!.customSelect(
        "SELECT id FROM journal_entries WHERE reference_type = 'cash_deposit' AND reference_id = ?",
        variables: <Variable<Object>>[Variable<String>(operationId)],
      ).getSingleOrNull();
      expect(journal, isNotNull);
      final journalLines = await SqliteMigrationManager.database!.customSelect(
        'SELECT account_id, debit, credit FROM journal_lines WHERE entry_id = ?',
        variables: <Variable<Object>>[
          Variable<String>(journal!.read<String>('id')),
        ],
      ).get();
      expect(journalLines, hasLength(2));
      final cashLine = journalLines.singleWhere(
        (line) => line.read<String>('account_id') == 'acc_cash',
      );
      final counterpartLine = journalLines.singleWhere(
        (line) => line.read<String>('account_id') == 'acc_owner_capital',
      );
      expect((cashLine.data['debit'] as num).toDouble(), depositAmount);
      expect((cashLine.data['credit'] as num).toDouble(), 0);
      expect((counterpartLine.data['debit'] as num).toDouble(), 0);
      expect((counterpartLine.data['credit'] as num).toDouble(), depositAmount);
    },
  );

  testWidgets(
    'AUD-T01C-M01-W2-CSH003-INVALID zero cash deposit is rejected without durable effects',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const actorId = 'm01-w2-cash-deposit-manager';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 cash deposit manager',
          username: actorId,
          roleId: 'm01-w2-cash-deposit-manager-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 cash deposit manager',
        permissions: const <AppPermission>{AppPermission.cashBoxManage},
        rememberLogin: false,
      );

      final identity = store.runtime.identity;
      const drawerId = 'm01-w2-cash-deposit-drawer';
      const sessionId = 'm01-w2-cash-deposit-session';
      const at = '2045-03-10T09:00:00.000Z';
      const openingBalance = 100.0;
      const depositAmount = 0.0;
      const expectedBalance = openingBalance;
      await SqliteMigrationManager.database!.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', ?, ?, ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(drawerId),
          const Variable<String>('M01-W2-DEPOSIT'),
          const Variable<String>('M01 W2 Deposit Drawer'),
          const Variable<double>(openingBalance),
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
        VALUES (?, ?, ?, ?, 'open', ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(sessionId),
          const Variable<String>('M01-W2-DEPOSIT-SHIFT'),
          const Variable<String>(drawerId),
          const Variable<String>(at),
          const Variable<double>(openingBalance),
          const Variable<double>(openingBalance),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
        ],
      );

      final counterpart = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT a.code, a.name, parent.code AS parent_code,
               parent.name AS parent_name
        FROM accounts a
        JOIN accounts parent ON parent.id = a.parent_id
        WHERE a.id = 'acc_owner_capital'
        ''',
      ).getSingle();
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
      expect(store.security.canManageCashBox, isTrue);

      await tester.tap(find.byTooltip('More cash operations'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cash deposit').last);
      await tester.pumpAndSettle();
      expect(find.text('Cash deposit'), findsOneWidget);

      final parentAccount = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField &&
            widget.decoration.labelText == 'Counterpart account',
      );
      expect(parentAccount, findsOneWidget);
      await tester.tap(parentAccount);
      await tester.pumpAndSettle();
      await tester.tap(find.text(parentLabel).last);
      await tester.pumpAndSettle();
      final derivedAccount = find.byWidgetPredicate(
        (widget) =>
            widget is DropdownButtonFormField &&
            widget.decoration.labelText == 'Derived account',
      );
      expect(derivedAccount, findsOneWidget);
      await tester.tap(derivedAccount);
      await tester.pumpAndSettle();
      await tester.tap(find.text(counterpartLabel).last);
      await tester.pumpAndSettle();

      final amount = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Amount',
      );
      expect(amount, findsOneWidget);
      await tester.enterText(amount, '0');
      await tester.tap(find.widgetWithText(FilledButton, 'Post'));
      await tester.pumpAndSettle();

      expect(find.text('Enter a valid amount.'), findsOneWidget);
      final operationCount = await SqliteMigrationManager.database!.customSelect(
        "SELECT COUNT(*) AS count FROM cash_operations WHERE cash_location_id = ?",
        variables: const [Variable<String>(drawerId)],
      ).getSingle();
      expect(operationCount.read<int>('count'), 0);
      final balance = await SqliteMigrationManager.database!.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const [Variable<String>(drawerId)],
      ).getSingle();
      expect((balance.read<num>('current_balance')).toDouble(), expectedBalance);
      final ledgerCount = await SqliteMigrationManager.database!.customSelect(
        "SELECT COUNT(*) AS count FROM cash_ledger_transactions WHERE type = 'cash_deposit' AND cash_location_id = ?",
        variables: const [Variable<String>(drawerId)],
      ).getSingle();
      expect(ledgerCount.read<int>('count'), 0);
      final journalCount = await SqliteMigrationManager.database!.customSelect(
        "SELECT COUNT(*) AS count FROM journal_entries j JOIN cash_operations o ON o.id = j.reference_id WHERE j.reference_type = 'cash_deposit' AND o.cash_location_id = ?",
        variables: const [Variable<String>(drawerId)],
      ).getSingle();
      expect(journalCount.read<int>('count'), 0);
    },
  );

}
