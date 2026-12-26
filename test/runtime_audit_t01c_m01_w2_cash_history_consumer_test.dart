import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/cash_ledger_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/features/cash/cash_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'AUD-T01C-M01-W2-CSH008-CROSS Cash history displays ledger row and details',
    (tester) async {
      tester.view.physicalSize = const Size(1440, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);

      final store = await support.readyPhase5SqliteStore();
      const actorId = 'm01-w2-cash-history-viewer';
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: actorId,
          fullName: 'M01 W2 cash history viewer',
          username: actorId,
          roleId: 'm01-w2-cash-history-viewer-role',
          passwordHash: '',
        ),
        currentRole: 'M01 W2 cash history viewer',
        permissions: const <AppPermission>{AppPermission.cashBoxView},
        rememberLogin: false,
      );

      final identity = store.runtime.identity;
      const drawerId = 'm01-w2-csh008-drawer';
      const sessionId = 'm01-w2-csh008-session';
      const ledgerId = 'm01-w2-csh008-ledger-row';
      const referenceNumber = 'M01-W2-HISTORY-REF';
      const at = '2045-03-11T10:00:00.000Z';
      await SqliteMigrationManager.database!.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 123.45, ?, ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(drawerId),
          const Variable<String>('M01-W2-HISTORY'),
          const Variable<String>('M01 W2 History Drawer'),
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
        VALUES (?, ?, ?, ?, 'open', 100, 123.45, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(sessionId),
          const Variable<String>('M01-W2-HISTORY-SHIFT'),
          const Variable<String>(drawerId),
          const Variable<String>(at),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
        ],
      );
      await CashLedgerService.current().append(
        id: ledgerId,
        type: 'cash_deposit',
        direction: 'in',
        amount: 23.45,
        cashLocationId: drawerId,
        cashDrawerSessionId: sessionId,
        referenceType: 'cash_deposit',
        referenceId: 'm01-w2-csh008-operation',
        referenceNumber: referenceNumber,
        partyName: 'M01 W2 History Counterparty',
        createdBy: 'M01 W2 cash history viewer',
        deviceId: identity.deviceId,
        branchId: identity.branchId,
        storeId: identity.storeId,
        notes: 'History consumer witness',
        occurredAt: DateTime.utc(2045, 3, 11, 10),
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
      expect(store.security.canViewCashBox, isTrue);
      expect(find.text(referenceNumber), findsOneWidget);

      final persisted = await SqliteMigrationManager.database!.customSelect(
        '''
        SELECT id, amount, direction, reference_number
        FROM cash_ledger_transactions WHERE id = ?
        ''',
        variables: const <Variable<Object>>[Variable<String>(ledgerId)],
      ).getSingle();
      expect(persisted.read<String>('id'), ledgerId);
      expect((persisted.read<num>('amount')).toDouble(), 23.45);
      expect(persisted.read<String>('direction'), 'in');
      expect(persisted.read<String>('reference_number'), referenceNumber);

      await tester.tap(find.text(referenceNumber));
      await tester.pumpAndSettle();
      expect(find.text('Cash movement details'), findsOneWidget);
      expect(find.text(ledgerId), findsOneWidget);
      expect(find.text('23.45 USD'), findsOneWidget);
      expect(find.textContaining(referenceNumber), findsOneWidget);

      final chunks = await store.sync.exportSnapshotChunks(kind: 'full_store');
      final payload = store.sync.snapshotPayloadFromChunks(chunks);
      final ledgerRows = (payload['cashLedgerTransactions'] as List<dynamic>)
          .cast<Map<String, dynamic>>();
      final snapshotRow = ledgerRows.singleWhere((row) => row['id'] == ledgerId);
      expect(snapshotRow['amount'], 23.45);
      expect(snapshotRow['direction'], 'in');
      expect(snapshotRow['reference_number'], referenceNumber);
    },
  );
}
