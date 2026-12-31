import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/services/cash_reversal_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-CSH003-REVERSAL deposit reversal compensates the drawer and preserves linked history',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final identity = store.runtime.identity;
      const drawerId = 'm01-w2-deposit-reversal-drawer';
      const sessionId = 'm01-w2-deposit-reversal-session';
      const at = '2045-03-10T09:00:00.000Z';
      await db.customInsert(
        '''
        INSERT INTO cash_locations
          (id, code, name, type, account_id, current_balance, created_at,
           updated_at, store_id, branch_id, device_id)
        VALUES (?, ?, ?, 'cash_drawer', 'acc_cash', 100, ?, ?, ?, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(drawerId),
          const Variable<String>('M01-W2-DEPOSIT-REVERSAL'),
          const Variable<String>('M01 W2 Deposit Reversal Drawer'),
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
        VALUES (?, ?, ?, ?, 'open', 100, 100, ?, ?)
        ''',
        variables: <Variable<Object>>[
          const Variable<String>(sessionId),
          const Variable<String>('M01-W2-DEPOSIT-REVERSAL-SHIFT'),
          const Variable<String>(drawerId),
          const Variable<String>(at),
          Variable<String>(identity.storeId),
          Variable<String>(identity.branchId),
        ],
      );

      final deposit = await CashOperationService(db, authorization: store).deposit(
        cashLocationId: drawerId,
        cashDrawerSessionId: sessionId,
        counterpartAccountId: 'acc_owner_capital',
        amount: 25,
        createdBy: 'M01 W2 deposit reversal actor',
        createdByUserId: store.security.activeUser?.id ?? '',
        deviceId: store.runtime.identity.deviceId,
        branchId: identity.branchId,
        storeId: identity.storeId,
        idempotencyKey: 'm01-w2-deposit-reversal-intent',
      );
      final original = await db.customSelect(
        '''
        SELECT id, direction, amount, reversal_of_id, reference_id
        FROM cash_ledger_transactions
        WHERE reference_type = 'cash_deposit' AND reference_id = ?
          AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(deposit.id)],
      ).getSingle();
      final originalLedgerId = original.read<String>('id');
      expect(original.read<String>('direction'), 'in');
      expect((original.read<num>('amount')).toDouble(), 25);
      expect(original.read<String>('reversal_of_id'), '');
      final originalOperation = await db.customSelect(
        'SELECT journal_entry_id FROM cash_operations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(deposit.id)],
      ).getSingle();
      final originalJournalId = originalOperation.read<String>('journal_entry_id');
      expect(
        await AccountingService.calculateCashDrawerExpectedCash(sessionId),
        125,
      );

      final reversals = await CashReversalService(db).reverseReference(
        referenceType: 'cash_deposit',
        referenceId: deposit.id,
        reason: 'M01 W2 exact deposit correction',
        createdBy: 'M01 W2 deposit reversal actor',
        createdByUserId: store.security.activeUser?.id ?? '',
        deviceId: identity.deviceId,
      );
      expect(reversals, 1);

      final reversal = await db.customSelect(
        '''
        SELECT id, direction, amount, reversal_of_id, reference_type, reference_id
        FROM cash_ledger_transactions
        WHERE reversal_of_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(originalLedgerId)],
      ).getSingle();
      expect(reversal.read<String>('direction'), 'out');
      expect((reversal.read<num>('amount')).toDouble(), 25);
      expect(reversal.read<String>('reversal_of_id'), originalLedgerId);
      expect(reversal.read<String>('reference_type'), 'cash_deposit_reversal');
      expect(reversal.read<String>('reference_id'), deposit.id);
      expect(
        await AccountingService.calculateCashDrawerExpectedCash(sessionId),
        100,
      );
      final location = await db.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(drawerId)],
      ).getSingle();
      expect((location.read<num>('current_balance')).toDouble(), 100);
      final operation = await db.customSelect(
        'SELECT status, reversal_reason FROM cash_operations WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(deposit.id)],
      ).getSingle();
      expect(operation.read<String>('status'), 'reversed');
      expect(
        operation.read<String>('reversal_reason'),
        'M01 W2 exact deposit correction',
      );

      final journal = await db.customSelect(
        '''
        SELECT id, status, reversed_entry_id
        FROM journal_entries
        WHERE deleted_at = '' AND (id = ? OR reversed_entry_id = ?)
        ORDER BY id
        ''',
        variables: <Variable<Object>>[
          Variable<String>(originalJournalId),
          Variable<String>(originalJournalId),
        ],
      ).get();
      expect(journal, hasLength(2));
      expect(
        journal.map((row) => row.read<String>('status')),
        containsAll(<String>['reversed', 'posted']),
      );
      expect(
        journal
            .where((row) => row.read<String>('reversed_entry_id').isNotEmpty)
            .single
            .read<String>('reversed_entry_id'),
        originalJournalId,
      );
      expect(
        await CashReversalService(db).reverseReference(
          referenceType: 'cash_deposit',
          referenceId: deposit.id,
          reason: 'duplicate retry',
          createdBy: 'M01 W2 deposit reversal actor',
          deviceId: identity.deviceId,
        ),
        0,
      );
      final reversalCount = await db.customSelect(
        'SELECT COUNT(*) AS count FROM cash_ledger_transactions WHERE reversal_of_id = ?',
        variables: <Variable<Object>>[Variable<String>(originalLedgerId)],
      ).getSingle();
      expect(reversalCount.read<int>('count'), 1);
    },
  );
}
