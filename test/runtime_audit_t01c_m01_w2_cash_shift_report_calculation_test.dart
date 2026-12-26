import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/services/cash_ledger_service.dart';
import 'package:ventio/core/services/cash_operation_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M01-W2-CSH011-CALC closed shift report inputs reconcile to persisted cash movements',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final identity = store.runtime.identity;
      await AccountingService.createCashLocation(
        name: 'M01 W2 shift calculation drawer',
        type: 'cash_drawer',
        code: 'M01-W2-CSH011-CALC',
        accountId: 'acc_cash',
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: identity.deviceId,
      );
      final location = await db.customSelect(
        "SELECT id FROM cash_locations WHERE code = 'M01-W2-CSH011-CALC'",
      ).getSingle();
      final cashLocationId = location.read<String>('id');
      await AccountingService.openCashDrawer(
        authorization: store,
        drawerNo: 'M01-W2-CSH011-SHIFT',
        openingBalance: 100,
        cashLocationId: cashLocationId,
        openedBy: 'M01 W2 shift report actor',
        openedByUserId: store.security.activeUser?.id ?? '',
        storeId: identity.storeId,
        branchId: identity.branchId,
        deviceId: identity.deviceId,
      );
      final sessionRow = await db.customSelect(
        "SELECT id FROM cash_drawer_sessions WHERE cash_location_id = ? AND status = 'open'",
        variables: <Variable<Object>>[Variable<String>(cashLocationId)],
      ).getSingle();
      final sessionId = sessionRow.read<String>('id');
      final cashOperations = CashOperationService(db, authorization: store);
      await cashOperations.deposit(
        cashLocationId: cashLocationId,
        cashDrawerSessionId: sessionId,
        counterpartAccountId: 'acc_owner_capital',
        amount: 20,
        createdBy: 'M01 W2 shift report actor',
        createdByUserId: store.security.activeUser?.id ?? '',
        deviceId: identity.deviceId,
        branchId: identity.branchId,
        storeId: identity.storeId,
        idempotencyKey: 'm01-w2-csh011-calc-deposit',
      );
      await cashOperations.withdrawal(
        cashLocationId: cashLocationId,
        cashDrawerSessionId: sessionId,
        counterpartAccountId: 'acc_rent_expense',
        amount: 10,
        createdBy: 'M01 W2 shift report actor',
        createdByUserId: store.security.activeUser?.id ?? '',
        deviceId: identity.deviceId,
        branchId: identity.branchId,
        storeId: identity.storeId,
        idempotencyKey: 'm01-w2-csh011-calc-withdrawal',
      );
      await AccountingService.closeCashDrawer(
        authorization: store,
        sessionId: sessionId,
        countedCash: 109,
        closedBy: 'M01 W2 shift report closer',
        closedByUserId: store.security.activeUser?.id ?? '',
      );

      final storedInputs = await db.customSelect(
        '''
        SELECT opening_balance, expected_cash, counted_cash, difference
        FROM cash_drawer_sessions
        WHERE id = ? AND status = 'closed'
        ''',
        variables: <Variable<Object>>[Variable<String>(sessionId)],
      ).getSingle();
      final persistedMovementTotals = await db.customSelect(
        '''
        SELECT
          COALESCE(SUM(CASE WHEN direction = 'in' THEN amount ELSE 0 END), 0) AS cash_in,
          COALESCE(SUM(CASE WHEN direction = 'out' THEN amount ELSE 0 END), 0) AS cash_out
        FROM cash_ledger_transactions
        WHERE cash_drawer_session_id = ? AND deleted_at = ''
        ''',
        variables: <Variable<Object>>[Variable<String>(sessionId)],
      ).getSingle();
      final opening = (storedInputs.data['opening_balance'] as num).toDouble();
      final cashIn = (persistedMovementTotals.data['cash_in'] as num).toDouble();
      final cashOut = (persistedMovementTotals.data['cash_out'] as num).toDouble();
      final counted = (storedInputs.data['counted_cash'] as num).toDouble();
      expect(opening, 100);
      expect(cashIn, 20);
      expect(cashOut, 11); // $10 withdrawal plus the $1 shortage reconciliation.
      expect(opening + cashIn - cashOut, counted);

      final reportSession = (await AccountingService.listClosedCashDrawerSessions(
        limit: 500,
      )).singleWhere((session) => session.id == sessionId);
      expect(reportSession.openingBalance, opening);
      expect(reportSession.expectedCash, 110);
      expect(reportSession.countedCash, counted);
      expect(reportSession.difference, -1);
      final reportMovements = await CashLedgerService(db).list(
        cashDrawerSessionId: sessionId,
        limit: 50,
      );
      expect(
        reportMovements.where((movement) => movement.isCashIn).fold<double>(
              0,
              (sum, movement) => sum + movement.amount,
            ),
        cashIn,
      );
      expect(
        reportMovements.where((movement) => !movement.isCashIn).fold<double>(
              0,
              (sum, movement) => sum + movement.amount,
            ),
        cashOut,
      );
    },
  );
}
