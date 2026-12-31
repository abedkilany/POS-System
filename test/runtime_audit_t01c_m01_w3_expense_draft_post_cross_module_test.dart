import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/accounting_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/expense.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

const _expenseId = 'm01-w3-exp001-cross-module-expense';
const _drawerCode = 'M01-W3-EXP001-DRAWER';
const _amount = 42.50;

Future<void> _openExpenseDrawer(AppStore store) async {
  await AccountingService.createCashLocation(
    name: 'M01 W3 expense posting drawer',
    type: 'cash_drawer',
    code: _drawerCode,
    isDefault: true,
    storeId: store.runtime.identity.storeId,
    branchId: store.runtime.identity.branchId,
    deviceId: store.sync.deviceId,
    createdBy: 'M01 W3 expense owner',
  );
  final location = await SqliteMigrationManager.database!.customSelect(
    "SELECT id FROM cash_locations WHERE code = ? AND deleted_at = ''",
    variables: const <Variable<Object>>[Variable<String>(_drawerCode)],
  ).getSingle();
  await AccountingService.openCashDrawer(
    authorization: store,
    drawerNo: _drawerCode,
    openingBalance: 100,
    cashLocationId: location.read<String>('id'),
    openedBy: 'M01 W3 expense owner',
    openedByUserId: store.security.activeUser!.id,
    storeId: store.runtime.identity.storeId,
    branchId: store.runtime.identity.branchId,
    deviceId: store.sync.deviceId,
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // AUD-T01C-M01-W3-EXP001-CROSS_MODULE
  test(
    'posting the same expense draft creates linked accounting and cash records',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await _openExpenseDrawer(store);
      await store.commerce.addOrUpdateExpense(
        Expense(
          id: _expenseId,
          title: 'M01 W3 cross-module utilities',
          category: 'Utilities',
          amount: _amount,
          date: DateTime.utc(2026, 12, 20),
          notes: 'M01 W3 draft to posted cash expense',
        ),
      );

      final draft = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, status, amount FROM expenses WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(_expenseId)],
      ).getSingle();
      expect(draft.read<String>('id'), _expenseId);
      expect(draft.read<String>('status'), 'Draft');
      expect(draft.read<double>('amount'), _amount);

      await store.commerce.postExpense(
        _expenseId,
        paidInCash: true,
        cashPaidAmount: _amount,
      );

      final posted = await SqliteMigrationManager.database!.customSelect(
        'SELECT id, status, amount, store_id, branch_id FROM expenses '
        'WHERE id = ?',
        variables: const <Variable<Object>>[Variable<String>(_expenseId)],
      ).getSingle();
      expect(posted.read<String>('id'), draft.read<String>('id'));
      expect(posted.read<String>('status'), 'Posted');
      expect(posted.read<double>('amount'), _amount);
      expect(posted.read<String>('store_id'), store.runtime.identity.storeId);
      expect(posted.read<String>('branch_id'), store.runtime.identity.branchId);

      final journal = await SqliteMigrationManager.database!.customSelect(
        "SELECT id, status, store_id, branch_id FROM journal_entries "
        "WHERE reference_type = 'expense' AND reference_id = ? "
        "AND deleted_at = ''",
        variables: const <Variable<Object>>[Variable<String>(_expenseId)],
      ).getSingle();
      expect(journal.read<String>('status'), 'posted');
      expect(journal.read<String>('store_id'), store.runtime.identity.storeId);
      expect(journal.read<String>('branch_id'), store.runtime.identity.branchId);
      final journalLines = await SqliteMigrationManager.database!.customSelect(
        'SELECT debit, credit FROM journal_lines WHERE entry_id = ? '
        'ORDER BY line_no',
        variables: <Variable<Object>>[
          Variable<String>(journal.read<String>('id')),
        ],
      ).get();
      expect(journalLines, hasLength(2));
      expect(
        journalLines.fold<double>(
          0,
          (total, line) => total + line.read<double>('debit'),
        ),
        _amount,
      );
      expect(
        journalLines.fold<double>(
          0,
          (total, line) => total + line.read<double>('credit'),
        ),
        _amount,
      );

      final operation = await SqliteMigrationManager.database!.customSelect(
        "SELECT operation_type, amount, cash_location_id, journal_entry_id "
        "FROM cash_operations WHERE idempotency_key = ? AND deleted_at = ''",
        variables: const <Variable<Object>>[
          Variable<String>('expense:$_expenseId'),
        ],
      ).getSingle();
      expect(operation.read<String>('operation_type'), 'expense');
      expect(operation.read<double>('amount'), _amount);
      expect(operation.read<String>('journal_entry_id'),
          journal.read<String>('id'));

      final cashLedger = await SqliteMigrationManager.database!.customSelect(
        "SELECT direction, amount, cash_location_id, reference_id "
        "FROM cash_ledger_transactions WHERE reference_type = 'expense' "
        'AND reference_id = ? AND deleted_at = \'\'',
        variables: const <Variable<Object>>[Variable<String>(_expenseId)],
      ).getSingle();
      expect(cashLedger.read<String>('direction'), 'out');
      expect(cashLedger.read<double>('amount'), _amount);
      expect(cashLedger.read<String>('cash_location_id'),
          operation.read<String>('cash_location_id'));
      expect(cashLedger.read<String>('reference_id'), _expenseId);

      final drawer = await SqliteMigrationManager.database!.customSelect(
        'SELECT current_balance FROM cash_locations WHERE id = ?',
        variables: <Variable<Object>>[
          Variable<String>(operation.read<String>('cash_location_id')),
        ],
      ).getSingle();
      expect(drawer.read<double>('current_balance'), 100 - _amount);
    },
  );
}
