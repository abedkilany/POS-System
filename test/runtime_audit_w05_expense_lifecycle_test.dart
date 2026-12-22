import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/expense.dart';
import 'phase5_manufacturing_transfer_test.dart' as fixture;

Expense _draft(AppStore store, String id, {String title = 'Rent', double amount = 80}) {
  final now = DateTime.utc(2026, 9, 5, 9);
  return Expense(id: id, title: title, category: 'Occupancy', amount: amount,
    date: now, notes: 'W05 draft lifecycle', status: 'Draft', createdAt: now,
    updatedAt: now, deviceId: store.runtime.identity.deviceId,
    storeId: store.runtime.identity.storeId, branchId: store.runtime.identity.branchId,
    lastModifiedByDeviceId: store.runtime.identity.deviceId);
}

Future<int> _rows(String table, String where) async {
  final row = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) n FROM $table WHERE $where').getSingle();
  return row.read<int>('n');
}

void main() {
  group('W05 expense lifecycle behavior', () {
    late AppStore store;
    setUp(() async { store = await fixture.readyPhase5SqliteStore(); });
    tearDown(() async { await fixture.shutdownPhase5SqliteStoreForTesting(); });

    test('[AUD-T01C-W05-010] create and edit draft persists user fields without posting financial records', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-draft-edit'));
      expect(store.commerce.expenses.singleWhere((e) => e.id == 'w05-draft-edit').status, 'Draft');
      expect(await _rows('expenses', "id='w05-draft-edit' AND expense_status='Draft'"), 1);
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-draft-edit', title: 'Monthly rent', amount: 93.40));
      final saved = store.commerce.expenses.singleWhere((e) => e.id == 'w05-draft-edit');
      expect(saved.title, 'Monthly rent'); expect(saved.amount, 93.40);
      expect(await _rows('expenses', "id='w05-draft-edit' AND expense_status='Draft' AND amount=93.4"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-draft-edit'"), 0);
    });

    test('[AUD-T01C-W05-011] draft rejects whitespace title, missing category and nonpositive amount without overwriting a valid row', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-invalid-draft'));
      for (final invalid in <Expense>[
        _draft(store, 'w05-invalid-draft', title: ' '),
        _draft(store, 'w05-invalid-draft').copyWith(category: ''),
        _draft(store, 'w05-invalid-draft', amount: 0),
        _draft(store, 'w05-invalid-draft', amount: -0.01),
      ]) {
        await expectLater(store.commerce.addOrUpdateExpense(invalid), throwsArgumentError);
      }
      final saved = store.commerce.expenses.singleWhere((e) => e.id == 'w05-invalid-draft');
      expect(saved.title, 'Rent'); expect(saved.amount, 80); expect(saved.category, 'Occupancy');
      expect(await _rows('expenses', "id='w05-invalid-draft' AND expense_status='Draft'"), 1);
    });

    test('[AUD-T01C-W05-012] deleting a draft soft deletes only the target and creates no journal', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-delete-draft'));
      await store.commerce.deleteDraftExpense('w05-delete-draft');
      expect(await _rows('expenses', "id='w05-delete-draft' AND deleted_at <> ''"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-delete-draft'"), 0);
      expect(await _rows('expenses', "id='w05-delete-draft' AND expense_status='Posted'"), 0);
    });

    test('[AUD-T01C-W05-013] posted expense cannot be draft edited or draft deleted; cancel is the supported reversal route', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-posted-lock'));
      await store.commerce.postExpense('w05-posted-lock', paidInCash: false);
      final posted = store.commerce.expenses.singleWhere((e) => e.id == 'w05-posted-lock');
      await expectLater(store.commerce.addOrUpdateExpense(posted.copyWith(amount: 90)), throwsStateError);
      await expectLater(store.commerce.deleteDraftExpense('w05-posted-lock'), throwsStateError);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-posted-lock' AND status='posted'"), 1);
      await store.commerce.cancelExpense('w05-posted-lock', reason: 'duplicate entry');
      expect(store.commerce.expenses.singleWhere((e) => e.id == 'w05-posted-lock').isCancelled, isTrue);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-posted-lock' AND status='posted'"), 2);
    });

    test('[AUD-T01C-W05-014] cancelling an already cancelled expense is idempotent', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-cancel-repeat'));
      await store.commerce.postExpense('w05-cancel-repeat', paidInCash: false);
      await store.commerce.cancelExpense('w05-cancel-repeat', reason: 'first');
      final firstCount = await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-cancel-repeat' AND status='posted'");
      await store.commerce.cancelExpense('w05-cancel-repeat', reason: 'duplicate callback');
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-cancel-repeat' AND status='posted'"), firstCount);
      expect(store.commerce.expenses.singleWhere((e) => e.id == 'w05-cancel-repeat').cancelReason, 'first');
    });
  });
}
