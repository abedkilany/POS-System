import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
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

  testWidgets(
    'cash history reversal appends an exact opposite ledger and journal entry',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final setup = (await tester.runAsync(() async {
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
          const Variable<String>('m01-w1-cash-reversal-run-location'),
          const Variable<String>('M01-W1-CASH-REVERSAL-RUN'),
          const Variable<String>('M01 W1 reversal run drawer'),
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
          cashLocationId: 'm01-w1-cash-reversal-run-location',
          amount: 12,
          counterpartAccountId: 'acc_owner_capital',
          createdBy: 'M01 W1 fixture actor',
          deviceId: deviceId,
          branchId: branchId,
          storeId: ready.runtime.identity.storeId,
          idempotencyKey: 'm01-w1-cash-history-reversal-run',
        );
        await _setCashHistoryActor(ready, canReverse: true);
        return (store: ready, operationId: deposit.id);
      }))!;

      await _mountCashPage(tester, setup.store);
      final oldMovements = find.text('All old cash movements');
      await tester.ensureVisible(oldMovements);
      await tester.tap(oldMovements);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      final depositRow = find.text('Cash deposit');
      expect(depositRow, findsOneWidget);
      await tester.tap(depositRow);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(TextButton, 'Reverse'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Reverse cash movement'), findsOneWidget);
      await tester.tap(find.widgetWithText(FilledButton, 'Reverse'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final db = SqliteMigrationManager.database!;
      final retried = await CashReversalService(db).reverseReference(
        referenceType: 'cash_deposit',
        referenceId: setup.operationId,
        reason: 'Cash history replay',
      );
      expect(retried, 0);
      final operation = await db.customSelect(
        'SELECT status, reversal_reason FROM cash_operations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(setup.operationId)],
      ).getSingle();
      expect(operation.read<String>('status'), 'reversed');
      expect(operation.read<String>('reversal_reason'),
          'Cash history reversal');
      final movements = await db.customSelect(
        "SELECT direction, amount, reversal_of_id FROM cash_ledger_transactions WHERE reference_id = ? AND deleted_at = '' ORDER BY reversal_of_id",
        variables: <Variable<Object>>[Variable<String>(setup.operationId)],
      ).get();
      expect(movements, hasLength(2));
      expect(movements.map((row) => row.read<String>('direction')).toSet(),
          <String>{'in', 'out'});
      expect(movements.every((row) => row.read<double>('amount') == 12),
          isTrue);
      expect(movements.where((row) => row.read<String>('reversal_of_id').isEmpty),
          hasLength(1));
      expect(movements.where((row) => row.read<String>('reversal_of_id').isNotEmpty),
          hasLength(1));
      final journal = await db.customSelect(
        "SELECT status FROM journal_entries WHERE reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(setup.operationId)],
      ).get();
      expect(journal.map((row) => row.read<String>('status')).toSet(),
          containsAll(<String>{'posted', 'reversed'}));
      final location = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-cash-reversal-run-location'),
        ],
      ).getSingle();
      expect(location.read<double>('current_balance'), 50);

      final chunks = await setup.store.sync.exportSnapshotChunks(
        kind: 'full_store',
      );
      final payload = setup.store.sync.snapshotPayloadFromChunks(chunks);
      final snapshotMovements =
          (payload['cashLedgerTransactions'] as List<dynamic>)
              .cast<Map<String, dynamic>>()
              .where((row) => row['reference_id'] == setup.operationId)
              .toList(growable: false);
      expect(snapshotMovements, hasLength(2));
      expect(
        snapshotMovements
            .where((row) => (row['reversal_of_id'] as String).isNotEmpty),
        hasLength(1),
      );
    },
  );

  testWidgets(
    'cash reversal failure rolls back ledger journal and balance together',
    (tester) async {
      final setup = await tester.runAsync(() async {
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
          const Variable<String>('m01-w1-cash-reversal-atomic-location'),
          const Variable<String>('M01-W1-CASH-REVERSAL-ATOMIC'),
          const Variable<String>('M01 W1 atomicity drawer'),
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
          cashLocationId: 'm01-w1-cash-reversal-atomic-location',
          amount: 12,
          counterpartAccountId: 'acc_owner_capital',
          deviceId: deviceId,
          branchId: branchId,
          storeId: ready.runtime.identity.storeId,
          idempotencyKey: 'm01-w1-cash-history-atomicity',
        );
        await db.customStatement('''
          CREATE TRIGGER m01_fail_cash_reversal
          BEFORE UPDATE OF status ON cash_operations
          WHEN NEW.status = 'reversed'
          BEGIN
            SELECT RAISE(ABORT, 'fixture reversal failure');
          END
          ''');
        return (db: db, operationId: deposit.id);
      });
      expect(setup, isNotNull);
      final fixture = setup!;

      await expectLater(
        CashReversalService(fixture.db).reverseReference(
          referenceType: 'cash_deposit',
          referenceId: fixture.operationId,
          reason: 'Cash history reversal',
        ),
        throwsA(anything),
      );
      final operation = await fixture.db.customSelect(
        'SELECT status FROM cash_operations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(fixture.operationId)],
      ).getSingle();
      expect(operation.read<String>('status'), 'posted');
      final movements = await fixture.db.customSelect(
        "SELECT direction, amount, reversal_of_id FROM cash_ledger_transactions WHERE reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(fixture.operationId)],
      ).get();
      expect(movements, hasLength(1));
      expect(movements.single.read<String>('direction'), 'in');
      expect(movements.single.read<double>('amount'), 12);
      expect(movements.single.read<String>('reversal_of_id'), '');
      final journal = await fixture.db.customSelect(
        "SELECT status FROM journal_entries WHERE reference_id = ? AND deleted_at = ''",
        variables: <Variable<Object>>[Variable<String>(fixture.operationId)],
      ).get();
      expect(journal.map((row) => row.read<String>('status')).toSet(),
          <String>{'posted'});
      final location = await fixture.db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('m01-w1-cash-reversal-atomic-location'),
        ],
      ).getSingle();
      expect(location.read<double>('current_balance'), 62);
    },
  );
}
