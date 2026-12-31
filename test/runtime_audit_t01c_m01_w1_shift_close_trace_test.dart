import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _setShiftCloseManager(AppStore store) async {
  const grants = <String>{
    AppPermission.cashBoxView,
    AppPermission.cashBoxManage,
  };
  await store.security.applySessionUser(
    activeUser: const AppUser(
      id: 'm01-w1-shift-close-manager',
      fullName: 'M01 W1 shift close manager',
      username: 'm01-w1-shift-close-manager',
      roleId: 'm01-w1-shift-close-role',
      passwordHash: '',
      extraPermissions: grants,
    ),
    currentRole: 'M01 W1 shift close manager',
    permissions: grants,
    rememberLogin: false,
  );
}

Widget _wrapCashPage(Widget child) => MaterialApp(
      locale: const Locale('en'),
      localizationsDelegates: const [
        AppLocalizations.delegate,
        GlobalMaterialLocalizations.delegate,
        GlobalWidgetsLocalizations.delegate,
        GlobalCupertinoLocalizations.delegate,
      ],
      supportedLocales: const [Locale('en'), Locale('ar')],
      home: Scaffold(body: child),
    );

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'closing a shift reconciles the counted amount against its ledger',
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
          const Variable<String>('m01-w1-shift-close-location'),
          const Variable<String>('M01-W1-SHIFT-CLOSE'),
          const Variable<String>('M01 W1 shift close drawer'),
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
          const Variable<String>('m01-w1-shift-close-session'),
          const Variable<String>('M01-W1-CLOSE-SHIFT'),
          const Variable<String>('m01-w1-shift-close-location'),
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
          const Variable<String>('m01-w1-shift-close-receipt'),
          const Variable<String>('m01-w1-shift-close-location'),
          const Variable<String>('m01-w1-shift-close-session'),
          const Variable<String>('2042-03-06T10:30:00.000Z'),
          const Variable<String>('2042-03-06T10:30:00.000Z'),
          const Variable<String>('2042-03-06T10:30:00.000Z'),
        ]);
        await _setShiftCloseManager(ready);
        return ready;
      }))!;
      final originalDatabase = SqliteMigrationManager.database!;

      await tester.pumpWidget(_wrapCashPage(CashPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(store.security.canManageCashBox, isTrue);
      final closeShift = find.widgetWithText(OutlinedButton, 'Close shift');
      expect(closeShift, findsOneWidget);
      await tester.tap(closeShift);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.textContaining('Expected: '), findsOneWidget);
      final counted = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Counted amount',
      );
      expect(counted, findsOneWidget);
      await tester.enterText(counted, '82');
      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final db = SqliteMigrationManager.database!;
      await expectLater(
        AccountingService.closeCashDrawer(
          authorization: store,
          sessionId: 'm01-w1-shift-close-session',
          countedCash: 82,
          closedBy: 'M01 W1 shift close manager',
        ),
        throwsStateError,
      );
      final session = await db.customSelect(
        'SELECT status, expected_cash, counted_cash, difference '
        'FROM cash_drawer_sessions WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-shift-close-session'),
        ],
      ).getSingle();
      expect(session.read<String>('status'), 'closed');
      expect(session.read<double>('expected_cash'), 87);
      expect(session.read<double>('counted_cash'), 82);
      expect(session.read<double>('difference'), -5);

      final ledger = await db.customSelect(
        'SELECT type, direction, amount, reference_type, reference_id '
        'FROM cash_ledger_transactions WHERE cash_drawer_session_id = ? '
        "AND deleted_at = '' ORDER BY amount DESC",
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-shift-close-session'),
        ],
      ).get();
      expect(ledger, hasLength(2));
      expect(ledger.first.read<String>('direction'), 'in');
      expect(ledger.first.read<double>('amount'), 12);
      expect(ledger.last.read<String>('type'), 'shortage');
      expect(ledger.last.read<String>('direction'), 'out');
      expect(ledger.last.read<double>('amount'), 5);
      expect(ledger.last.read<String>('reference_type'), 'cash_reconciliation');
      expect(ledger.last.read<String>('reference_id'),
          'm01-w1-shift-close-session');

      final reconciliation = await db.customSelect(
        "SELECT je.status, jl.account_id, jl.debit, jl.credit "
        "FROM journal_entries je JOIN journal_lines jl ON jl.entry_id = je.id "
        "WHERE je.reference_type = 'cash_reconciliation' AND je.reference_id = ? "
        "AND je.deleted_at = ''",
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-shift-close-session'),
        ],
      ).get();
      expect(reconciliation, hasLength(2));
      expect(reconciliation.map((row) => row.read<String>('status')).toSet(),
          <String>{'posted'});
      final cashLine =
          reconciliation.singleWhere((row) => row.read<String>('account_id') == 'acc_cash');
      expect(cashLine.read<double>('debit'), 0);
      expect(cashLine.read<double>('credit'), 5);
      final adjustmentLine = reconciliation.singleWhere(
          (row) => row.read<String>('account_id') != 'acc_cash');
      expect(adjustmentLine.read<double>('debit'), 5);
      expect(adjustmentLine.read<double>('credit'), 0);

      final location = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-shift-close-location'),
        ],
      ).getSingle();
      expect(location.read<double>('current_balance'), 82);
      expect(find.widgetWithText(OutlinedButton, 'Close shift'), findsNothing);

      await tester.pumpWidget(const SizedBox.shrink());
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final reopenedStore = await tester.runAsync(() async {
        await support.shutdownPhase5SqliteStoreForTesting();
        final foundation =
            await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
        expect(foundation.sqliteFoundationReady, isTrue);
        final reopenedDatabase = SqliteMigrationManager.database!;
        expect(identical(reopenedDatabase, originalDatabase), isFalse);
        await LocalDatabaseService.useSqliteDatabaseForTesting(reopenedDatabase);
        await LocalDatabaseService.initialize();
        final reopened = AppStore();
        addTearDown(() async {
          await reopened.runtime.prepareForShutdown();
          reopened.dispose();
        });
        await reopened.runtime.initialize();
        expect(await reopened.security.login('owner', 'OwnerPass123'), isTrue);
        await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);
        return reopened;
      });
      expect(reopenedStore, isNotNull);
      final reopenedSession = await SqliteMigrationManager.database!.customSelect(
        'SELECT status, expected_cash, counted_cash, difference '
        'FROM cash_drawer_sessions WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-shift-close-session'),
        ],
      ).getSingle();
      expect(reopenedSession.read<String>('status'), 'closed');
      expect(reopenedSession.read<double>('expected_cash'), 87);
      expect(reopenedSession.read<double>('counted_cash'), 82);
      expect(reopenedSession.read<double>('difference'), -5);
    },
  );

  testWidgets(
    'shift close failure rolls back reconciliation and location writes',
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
          const Variable<String>('m01-w1-shift-close-fail-location'),
          const Variable<String>('M01-W1-SHIFT-CLOSE-FAIL'),
          const Variable<String>('M01 W1 shift close fail drawer'),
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
          const Variable<String>('m01-w1-shift-close-fail-session'),
          const Variable<String>('M01-W1-CLOSE-FAIL'),
          const Variable<String>('m01-w1-shift-close-fail-location'),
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
          const Variable<String>('m01-w1-shift-close-fail-receipt'),
          const Variable<String>('m01-w1-shift-close-fail-location'),
          const Variable<String>('m01-w1-shift-close-fail-session'),
          const Variable<String>('2042-03-06T10:30:00.000Z'),
          const Variable<String>('2042-03-06T10:30:00.000Z'),
          const Variable<String>('2042-03-06T10:30:00.000Z'),
        ]);
        await db.customStatement('''
          CREATE TRIGGER m01_fail_shift_close
          BEFORE UPDATE OF status ON cash_drawer_sessions
          WHEN NEW.status = 'closed'
          BEGIN
            SELECT RAISE(ABORT, 'fixture shift close failure');
          END
          ''');
        await _setShiftCloseManager(ready);
        return ready;
      }))!;

      await tester.pumpWidget(_wrapCashPage(CashPage(store: store)));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final closeShift = find.widgetWithText(OutlinedButton, 'Close shift');
      expect(closeShift, findsOneWidget);
      await tester.tap(closeShift);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final counted = find.byWidgetPredicate(
        (widget) =>
            widget is TextField &&
            widget.decoration?.labelText == 'Counted amount',
      );
      await tester.enterText(counted, '82');
      await tester.tap(find.widgetWithText(FilledButton, 'Close'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final db = SqliteMigrationManager.database!;
      final session = await db.customSelect(
        'SELECT status, expected_cash, counted_cash, difference '
        'FROM cash_drawer_sessions WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-shift-close-fail-session'),
        ],
      ).getSingle();
      expect(session.read<String>('status'), 'open');
      expect(session.read<double>('expected_cash'), 75);
      expect(session.read<double>('counted_cash'), 0);
      expect(session.read<double>('difference'), 0);
      final ledger = await db.customSelect(
        "SELECT type, direction, amount, reference_type FROM cash_ledger_transactions WHERE cash_drawer_session_id = ? AND deleted_at = ''",
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-shift-close-fail-session'),
        ],
      ).get();
      expect(ledger, hasLength(1));
      expect(ledger.single.read<String>('type'), 'receipt');
      expect(ledger.single.read<String>('direction'), 'in');
      expect(ledger.single.read<double>('amount'), 12);
      expect(ledger.single.read<String>('reference_type'), '');
      final reconciliationCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM journal_entries WHERE reference_type = 'cash_reconciliation' AND reference_id = ?",
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-shift-close-fail-session'),
        ],
      ).getSingle();
      expect(reconciliationCount.read<int>('n'), 0);
      final location = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-shift-close-fail-location'),
        ],
      ).getSingle();
      expect(location.read<double>('current_balance'), 87);
    },
  );
}
