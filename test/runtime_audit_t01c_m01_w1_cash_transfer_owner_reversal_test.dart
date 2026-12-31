import 'package:drift/drift.dart';
import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/features/cash/cash_history_panel.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  late AppStore store;

  setUp(() async {
    store = await support.readyPhase5SqliteStore();
  });

  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  testWidgets(
    'CSH-005 owner reversal restores both cash locations and links compensations',
    (tester) async {
      final database = SqliteMigrationManager.database!;
      final now = DateTime.now().toUtc().toIso8601String();
      const sourceId = 'm01-w1-csh005-source';
      const destinationId = 'm01-w1-csh005-destination';
      const sourceSessionId = 'm01-w1-csh005-source-session';

      await database.customInsert('''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 100, ?, ?, ?, ?, ?)
        ''', variables: <Variable<Object>>[
        const Variable<String>(sourceId),
        const Variable<String>('M01-W1-CSH005-SOURCE'),
        const Variable<String>('M01 W1 CSH005 source drawer'),
        Variable<String>(now),
        Variable<String>(now),
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(store.runtime.identity.branchId),
        Variable<String>(store.runtime.identity.deviceId),
      ]);
      await database.customInsert('''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, 'main_vault', 'acc_cash', 50, ?, ?, ?, ?, ?)
        ''', variables: <Variable<Object>>[
        const Variable<String>(destinationId),
        const Variable<String>('M01-W1-CSH005-DEST'),
        const Variable<String>('M01 W1 CSH005 destination vault'),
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
        VALUES (?, ?, ?, ?, 'open', 100, 100, ?, ?)
        ''', variables: <Variable<Object>>[
        const Variable<String>(sourceSessionId),
        const Variable<String>('M01-W1-CSH005-SESSION'),
        const Variable<String>(sourceId),
        Variable<String>(now),
        Variable<String>(store.runtime.identity.storeId),
        Variable<String>(store.runtime.identity.branchId),
      ]);

      final transferId = await AccountingService.createCashTransfer(
        authorization: store,
        fromLocationId: sourceId,
        toLocationId: destinationId,
        amount: 25,
        fromSessionId: sourceSessionId,
        storeId: store.runtime.identity.storeId,
        branchId: store.runtime.identity.branchId,
        deviceId: store.runtime.identity.deviceId,
        idempotencyKey: 'm01-w1-csh005-transfer',
      );
      final transfer = await database.customSelect(
        'SELECT transfer_no, journal_entry_id, status FROM cash_transfers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(transferId)],
      ).getSingle();
      final transferNo = transfer.read<String>('transfer_no');
      final journalId = transfer.read<String>('journal_entry_id');
      expect(transfer.read<String>('status'), 'posted');

      final originalMovements = await database.customSelect(
        '''
        SELECT id, direction, amount, cash_location_id
        FROM cash_ledger_transactions
        WHERE reference_type = 'cash_transfer' AND reference_id = ?
          AND reversal_of_id = '' AND deleted_at = ''
        ORDER BY cash_location_id
        ''',
        variables: <Variable<Object>>[Variable<String>(transferId)],
      ).get();
      expect(originalMovements, hasLength(2));
      expect(await _balance(sourceId), 75);
      expect(await _balance(destinationId), 75);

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
            cashLocationId: sourceId,
            currentSessionId: sourceSessionId,
            refreshKey: 0,
          ),
        ),
      ));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(store.security.canManageAccounting, isTrue);
      await tester.tap(find.textContaining(transferNo).first);
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      expect(find.text('Reverse cash movement'), findsOneWidget);
      await tester.tap(find.text('Reverse cash movement'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));
      await tester.tap(find.widgetWithText(FilledButton, 'Reverse'));
      await tester.pumpAndSettle(const Duration(milliseconds: 100));

      final savedTransfer = await database.customSelect(
        'SELECT status, reversed_at, reversal_reason FROM cash_transfers WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(transferId)],
      ).getSingle();
      expect(savedTransfer.read<String>('status'), 'void');
      expect(savedTransfer.read<String>('reversed_at'), isNotEmpty);
      expect(savedTransfer.read<String>('reversal_reason'),
          'Cash history reversal');
      expect(await _balance(sourceId), 100);
      expect(await _balance(destinationId), 50);

      final reversalMovements = await database.customSelect(
        '''
        SELECT reversal_of_id, direction, amount, cash_location_id
        FROM cash_ledger_transactions
        WHERE reversal_of_id IN (?, ?) AND deleted_at = ''
        ORDER BY cash_location_id
        ''',
        variables: <Variable<Object>>[
          Variable<String>(originalMovements[0].read<String>('id')),
          Variable<String>(originalMovements[1].read<String>('id')),
        ],
      ).get();
      expect(reversalMovements, hasLength(2));
      for (var i = 0; i < originalMovements.length; i++) {
        final original = originalMovements[i];
        final compensation = reversalMovements.singleWhere(
          (row) =>
              row.read<String>('reversal_of_id') == original.read<String>('id'),
        );
        expect(compensation.read<String>('direction'),
            original.read<String>('direction') == 'in' ? 'out' : 'in');
        expect(compensation.read<double>('amount'),
            original.read<double>('amount'));
        expect(compensation.read<String>('cash_location_id'),
            original.read<String>('cash_location_id'));
      }

      final journalRows = await database.customSelect(
        '''
        SELECT id, status, reversed_entry_id
        FROM journal_entries
        WHERE id = ? OR reversed_entry_id = ?
        ORDER BY id
        ''',
        variables: <Variable<Object>>[
          Variable<String>(journalId),
          Variable<String>(journalId),
        ],
      ).get();
      expect(journalRows, hasLength(2));
      expect(journalRows.where((row) => row.read<String>('id') == journalId)
          .single.read<String>('status'), 'reversed');
      expect(journalRows.where((row) => row.read<String>('reversed_entry_id') == journalId)
          .single.read<String>('status'), 'posted');
      expect(journalRows.where((row) => row.read<String>('reversed_entry_id') == journalId)
          .single.read<String>('reversed_entry_id'), journalId);
    },
  );
}

Future<double> _balance(String locationId) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT current_balance FROM cash_locations WHERE id = ?',
    variables: <Variable<Object>>[Variable<String>(locationId)],
  ).getSingle();
  return (row.data['current_balance'] as num).toDouble();
}
