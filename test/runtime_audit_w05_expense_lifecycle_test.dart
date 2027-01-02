import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/expense.dart';
import 'package:ventio/models/user_role.dart';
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
      expect(store.sync.changes.where((c) => c.entityType == 'expense' && c.entityId == 'w05-draft-edit').map((c) => c.operation), containsAll(<String>['create', 'update']));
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

    test('[AUD-T01C-W05-015] expense create permission denial leaves no draft row or sync operation', () async {
      final actor = store.security.activeUser!;
      await store.security.applySessionUser(activeUser: actor.copyWith(deniedPermissions: <String>{AppPermission.expensesManage}),
        currentRole: 'Admin', permissions: Set<String>.from(AppPermission.all), rememberLogin: true);
      await expectLater(store.commerce.addOrUpdateExpense(_draft(store, 'w05-denied-create')), throwsStateError);
      expect(await _rows('expenses', "id='w05-denied-create'"), 0);
      expect(store.sync.changes.where((c) => c.entityType == 'expense' && c.entityId == 'w05-denied-create'), isEmpty);
    });

    test('[AUD-T01C-W05-016] simultaneous create requests for one expense ID leave one persisted draft', () async {
      final request = _draft(store, 'w05-concurrent-create');
      await Future.wait(<Future<void>>[
        store.commerce.addOrUpdateExpense(request),
        store.commerce.addOrUpdateExpense(request),
      ]);
      expect(await _rows('expenses', "id='w05-concurrent-create' AND expense_status='Draft' AND amount=80"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-concurrent-create'"), 0);
    });

    test('[AUD-T01C-W05-017] simultaneous draft deletes leave one tombstone and no posted finance', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-concurrent-delete'));
      await Future.wait(<Future<void>>[
        store.commerce.deleteDraftExpense('w05-concurrent-delete'),
        store.commerce.deleteDraftExpense('w05-concurrent-delete'),
      ]);
      expect(await _rows('expenses', "id='w05-concurrent-delete' AND deleted_at <> ''"), 1);
      expect(await _rows('sync_events', "entity_type='expense' AND entity_id='w05-concurrent-delete' AND operation='delete'"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-concurrent-delete'"), 0);
      final version = await SqliteMigrationManager.database!.customSelect(
        "SELECT version FROM expenses WHERE id='w05-concurrent-delete'",
      ).getSingle();
      await store.commerce.deleteDraftExpense('w05-concurrent-delete');
      final afterReplay = await SqliteMigrationManager.database!.customSelect(
        "SELECT version FROM expenses WHERE id='w05-concurrent-delete'",
      ).getSingle();
      expect(afterReplay.read<int>('version'), version.read<int>('version'));
      expect(await _rows('sync_events', "entity_type='expense' AND entity_id='w05-concurrent-delete' AND operation='delete'"), 1);
    });

    test('[AUD-T01C-W05-018] bulk expense posting independently totals two credit expenses and persists one journal per expense', () async {
      final first = _draft(store, 'w05-bulk-a', title: 'Bulk A', amount: 12);
      final second = _draft(store, 'w05-bulk-b', title: 'Bulk B', amount: 18);
      await store.commerce.createAndPostExpensesBulk(<Expense>[first, second]);
      expect(store.commerce.expenses.where((e) => e.id == 'w05-bulk-a' || e.id == 'w05-bulk-b').every((e) => e.isPosted), isTrue);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id IN ('w05-bulk-a','w05-bulk-b') AND status='posted'"), 2);
      final debit = await SqliteMigrationManager.database!.customSelect("SELECT SUM(jl.debit) total FROM journal_lines jl JOIN journal_entries je ON je.id=jl.entry_id WHERE je.reference_type='expense' AND je.reference_id IN ('w05-bulk-a','w05-bulk-b') AND je.deleted_at='' AND je.status='posted'").getSingle();
      expect((debit.data['total'] as num).toDouble(), 30);
      expect(store.sync.changes.where((c) => c.entityType == 'expense' && (c.entityId == 'w05-bulk-a' || c.entityId == 'w05-bulk-b') && c.operation == 'post').length, 2);
    });

    test('[AUD-T01C-W05-019] retrying bulk post does not add duplicate journals', () async {
      final batch = <Expense>[_draft(store, 'w05-bulk-retry-a', amount: 12), _draft(store, 'w05-bulk-retry-b', amount: 18)];
      await store.commerce.createAndPostExpensesBulk(batch);
      await expectLater(store.commerce.createAndPostExpensesBulk(batch), throwsStateError);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id IN ('w05-bulk-retry-a','w05-bulk-retry-b') AND status='posted'"), 2);
    });

    test('[AUD-T01C-W05-020] bulk post permission denial leaves all batch rows absent', () async {
      final actor = store.security.activeUser!;
      await store.security.applySessionUser(activeUser: actor.copyWith(deniedPermissions: <String>{AppPermission.expensesManage}),
        currentRole: 'Admin', permissions: Set<String>.from(AppPermission.all), rememberLogin: true);
      await expectLater(store.commerce.createAndPostExpensesBulk(<Expense>[
        _draft(store, 'w05-bulk-denied-a'), _draft(store, 'w05-bulk-denied-b')]), throwsStateError);
      expect(await _rows('expenses', "id IN ('w05-bulk-denied-a','w05-bulk-denied-b')"), 0);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id IN ('w05-bulk-denied-a','w05-bulk-denied-b')"), 0);
    });

    test('[AUD-T01C-W05-021] cancelling a bulk-posted credit expense writes the inverse while retaining both entries', () async {
      await store.commerce.createAndPostExpensesBulk(<Expense>[
        _draft(store, 'w05-bulk-reverse', amount: 24)]);
      await store.commerce.cancelExpense('w05-bulk-reverse', reason: 'bulk reversal');
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-bulk-reverse' AND status='posted'"), 2);
      expect(store.commerce.expenses.singleWhere((e) => e.id == 'w05-bulk-reverse').isCancelled, isTrue);
    });

    test('[AUD-T01C-W05-022] posting an expense records the post operation in the local sync stream', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-post-sync', amount: 24));
      await store.commerce.postExpense('w05-post-sync', paidInCash: false);
      expect(store.sync.changes.where((c) => c.entityType == 'expense' && c.entityId == 'w05-post-sync').map((c) => c.operation), contains('post'));
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-post-sync' AND status='posted'"), 1);
    });

    test('[AUD-T01C-W05-023] failed draft persistence leaves no SQLite row', () async {
      await SqliteMigrationManager.database!.customStatement('''CREATE TRIGGER w05_abort_draft BEFORE INSERT ON expenses
        WHEN NEW.id='w05-create-fail' BEGIN SELECT RAISE(ABORT, 'W05 injected draft failure'); END;''');
      await expectLater(store.commerce.addOrUpdateExpense(_draft(store, 'w05-create-fail')), throwsA(anything));
      expect(await _rows('expenses', "id='w05-create-fail'"), 0);
    });

    test('[AUD-T01C-W05-024] repeating the same draft update retains the intended values and one expense row', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-update-retry'));
      final revised = _draft(store, 'w05-update-retry', title: 'Rent revised', amount: 91.25);
      await store.commerce.addOrUpdateExpense(revised);
      await store.commerce.addOrUpdateExpense(revised);
      expect(await _rows('expenses', "id='w05-update-retry' AND expense_status='Draft' AND amount=91.25"), 1);
      expect(store.commerce.expenses.singleWhere((e) => e.id == 'w05-update-retry').title, 'Rent revised');
    });

    test('[AUD-T01C-W05-025] posted credit edit persists revised value and matching expense journal', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-edit-posted', amount: 80));
      await store.commerce.postExpense('w05-edit-posted', paidInCash: false);
      final edited = await store.commerce.editPostedExpense(expenseId: 'w05-edit-posted', expectedVersion: 1, amount: 95);
      expect(edited.amount, 95); expect(edited.version, 2);
      expect(await _rows('expenses', "id='w05-edit-posted' AND expense_status='Posted' AND version=2 AND amount=95"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-edit-posted:expense_edit:v2' AND status='posted'"), 1);
      expect(await _rows('journal_entries', "reversed_entry_id IN (SELECT id FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-edit-posted') AND status='posted'"), 1);
      final debit = await SqliteMigrationManager.database!.customSelect("SELECT SUM(jl.debit) total FROM journal_lines jl JOIN journal_entries je ON je.id=jl.entry_id WHERE je.reference_id='w05-edit-posted:expense_edit:v2' AND je.status='posted' AND je.deleted_at='' ").getSingle();
      expect((debit.data['total'] as num).toDouble(), 95);
    });

    test('[AUD-T01C-W05-026] posted edit retry with stale version cannot change the committed amount', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-edit-version', amount: 80));
      await store.commerce.postExpense('w05-edit-version', paidInCash: false);
      await store.commerce.editPostedExpense(expenseId: 'w05-edit-version', expectedVersion: 1, amount: 95);
      await expectLater(store.commerce.editPostedExpense(expenseId: 'w05-edit-version', expectedVersion: 1, amount: 96), throwsStateError);
      expect(await _rows('expenses', "id='w05-edit-version' AND expense_status='Posted' AND version=2 AND amount=95"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-edit-version:expense_edit:v2' AND status='posted'"), 1);
    });

    test('[AUD-T01C-W05-027] concurrent posted edits with one expected version commit exactly one revision', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-edit-race', amount: 80));
      await store.commerce.postExpense('w05-edit-race', paidInCash: false);
      Future<bool> edit(double amount) async {
        try { await store.commerce.editPostedExpense(expenseId: 'w05-edit-race', expectedVersion: 1, amount: amount); return true; }
        on StateError { return false; }
      }
      final results = await Future.wait(<Future<bool>>[edit(95), edit(96)]);
      expect(results.where((ok) => ok).length, 1);
      expect(await _rows('expenses', "id='w05-edit-race' AND expense_status='Posted' AND version=2"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id LIKE 'w05-edit-race:expense_edit:v%' AND status='posted'"), 1);
      final amount = await SqliteMigrationManager.database!.customSelect("SELECT amount FROM expenses WHERE id='w05-edit-race'").getSingle();
      expect(<double>[95, 96], contains((amount.data['amount'] as num).toDouble()));
    });

    test('[AUD-T01C-W05-028] failed posted edit rolls back old accounting and expense state', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-edit-fail', amount: 80));
      await store.commerce.postExpense('w05-edit-fail', paidInCash: false);
      await SqliteMigrationManager.database!.customStatement('''CREATE TRIGGER w05_abort_posted_edit BEFORE UPDATE ON expenses
        WHEN OLD.id='w05-edit-fail' BEGIN SELECT RAISE(ABORT, 'W05 injected edit failure'); END;''');
      await expectLater(store.commerce.editPostedExpense(expenseId: 'w05-edit-fail', expectedVersion: 1, amount: 95), throwsA(anything));
      expect(await _rows('expenses', "id='w05-edit-fail' AND expense_status='Posted' AND version=1 AND amount=80"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-edit-fail' AND status='posted'"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-edit-fail:expense_edit:v2'"), 0);
    });

    test('[AUD-T01C-W05-036] draft edit persists revised amount without adding finance rows', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-edit-persisted', amount: 80));
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-edit-persisted', title: 'Rent revised', amount: 93.40));
      expect(await _rows('expenses', "id='w05-edit-persisted' AND expense_status='Draft' AND amount=93.4"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-edit-persisted'"), 0);
    });

    test('[AUD-T01C-W05-037] create draft calculates no posting and retains the entered independent amount', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-create-oracle', amount: 93.40));
      expect(store.commerce.expenses.singleWhere((e) => e.id == 'w05-create-oracle').amount, 93.40);
      expect(await _rows('expenses', "id='w05-create-oracle' AND amount=93.4"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-create-oracle'"), 0);
    });

    test('[AUD-T01C-W05-038] creating and revising a draft emits distinct local sync operations', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-create-sync'));
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-create-sync', title: 'Revised'));
      final ops = store.sync.changes.where((c) => c.entityType == 'expense' && c.entityId == 'w05-create-sync').map((c) => c.operation).toList();
      expect(ops, containsAll(<String>['create', 'update']));
    });

    test('[AUD-T01C-W05-039] updating an expense draft publishes its update operation', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-update-sync'));
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-update-sync', title: 'Updated draft'));
      expect(store.sync.changes.where((c) => c.entityType == 'expense' && c.entityId == 'w05-update-sync').map((c) => c.operation), contains('update'));
      expect(await _rows('expenses', "id='w05-update-sync' AND title='Updated draft'"), 1);
    });

    test('[AUD-T01C-W05-040] posted expense cancellation retains a linked inverse journal', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-post-cancel-inverse', amount: 80));
      await store.commerce.postExpense('w05-post-cancel-inverse', paidInCash: false);
      await store.commerce.cancelExpense('w05-post-cancel-inverse', reason: 'inverse check');
      expect(await _rows('journal_entries', "reversed_entry_id IN (SELECT id FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-post-cancel-inverse') AND status='posted'"), 1);
      expect(store.commerce.expenses.singleWhere((e) => e.id == 'w05-post-cancel-inverse').isCancelled, isTrue);
    });

    test('[AUD-T01C-W05-041] posted expense cannot be edited through the draft update route', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-edit-guard', amount: 80));
      await store.commerce.postExpense('w05-edit-guard', paidInCash: false);
      final posted = store.commerce.expenses.singleWhere((e) => e.id == 'w05-edit-guard');
      await expectLater(store.commerce.addOrUpdateExpense(posted.copyWith(amount: 90)), throwsStateError);
      expect(await _rows('expenses', "id='w05-edit-guard' AND expense_status='Posted' AND amount=80"), 1);
    });

    test('[AUD-T01C-W05-042] overlapping draft edits serialize to one persisted expense row', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-update-race'));
      await Future.wait(<Future<void>>[
        store.commerce.addOrUpdateExpense(_draft(store, 'w05-update-race', title: 'Update A', amount: 81)),
        store.commerce.addOrUpdateExpense(_draft(store, 'w05-update-race', title: 'Update B', amount: 82)),
      ]);
      expect(await _rows('expenses', "id='w05-update-race' AND expense_status='Draft'"), 1);
      final row = await SqliteMigrationManager.database!.customSelect("SELECT amount,title FROM expenses WHERE id='w05-update-race'").getSingle();
      expect(<double>[81,82], contains((row.data['amount'] as num).toDouble()));
      expect(<String>['Update A','Update B'], contains(row.data['title']));
    });

    test('[AUD-T01C-W05-043] concurrent draft deletes persist one tombstone only', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-delete-race-extra'));
      await Future.wait(<Future<void>>[
        store.commerce.deleteDraftExpense('w05-delete-race-extra'),
        store.commerce.deleteDraftExpense('w05-delete-race-extra'),
      ]);
      expect(await _rows('expenses', "id='w05-delete-race-extra' AND deleted_at <> ''"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-delete-race-extra'"), 0);
    });

    test('[AUD-T01C-W05-044] each bulk posted expense has a local sync post event', () async {
      await store.commerce.createAndPostExpensesBulk(<Expense>[
        _draft(store, 'w05-bulk-sync-a', amount: 12), _draft(store, 'w05-bulk-sync-b', amount: 18)]);
      expect(store.sync.changes.where((c) => c.entityType == 'expense' && (c.entityId == 'w05-bulk-sync-a' || c.entityId == 'w05-bulk-sync-b') && c.operation == 'post').length, 2);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id IN ('w05-bulk-sync-a','w05-bulk-sync-b') AND status='posted'"), 2);
    });

    test('[AUD-T01C-W05-045] posted expense edit rebuilds accounting at its revised amount', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-edit-accounting', amount: 80));
      await store.commerce.postExpense('w05-edit-accounting', paidInCash: false);
      await store.commerce.editPostedExpense(expenseId: 'w05-edit-accounting', expectedVersion: 1, amount: 95);
      final row = await SqliteMigrationManager.database!.customSelect("SELECT SUM(jl.debit) total FROM journal_lines jl JOIN journal_entries je ON je.id=jl.entry_id WHERE je.reference_id='w05-edit-accounting:expense_edit:v2' AND je.status='posted' AND je.deleted_at='' ").getSingle();
      expect((row.data['total'] as num).toDouble(), 95);
      expect(await _rows('expenses', "id='w05-edit-accounting' AND amount=95 AND version=2"), 1);
    });

    test('[AUD-T01C-W05-046] posted expense edit records original journal and linked inverse before repost', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-edit-reverse', amount: 80));
      await store.commerce.postExpense('w05-edit-reverse', paidInCash: false);
      await store.commerce.editPostedExpense(expenseId: 'w05-edit-reverse', expectedVersion: 1, amount: 95);
      expect(await _rows('journal_entries', "reversed_entry_id IN (SELECT id FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-edit-reverse') AND status='posted'"), 1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-edit-reverse:expense_edit:v2' AND status='posted'"), 1);
    });

    test('[AUD-T01C-W05-050] editing a draft stores its requested amount without financial posting', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-draft-calculation', amount: 80));
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-draft-calculation', amount: 91.25));
      final row = await SqliteMigrationManager.database!.customSelect("SELECT amount,expense_status FROM expenses WHERE id='w05-draft-calculation'").getSingle();
      expect((row.data['amount'] as num).toDouble(), 91.25);
      expect(row.data['expense_status'], 'Draft');
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-draft-calculation'"), 0);
    });

    test('[AUD-T01C-W05-056] posted expense edit permission denial preserves original document and journal', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-edit-denied', amount: 80));
      await store.commerce.postExpense('w05-edit-denied', paidInCash: false);
      final actor = store.security.activeUser!;
      await store.security.applySessionUser(activeUser:actor.copyWith(deniedPermissions:<String>{AppPermission.expensesManage}),currentRole:'Admin',permissions:Set<String>.from(AppPermission.all),rememberLogin:true);
      await expectLater(store.commerce.editPostedExpense(expenseId:'w05-edit-denied',expectedVersion:1,amount:95),throwsStateError);
      expect(await _rows('expenses', "id='w05-edit-denied' AND expense_status='Posted' AND version=1 AND amount=80"),1);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-edit-denied' AND status='posted'"),1);
    });

    test('[AUD-T01C-W05-057] cancellation permission denial leaves posted expense and journal intact', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-cancel-denied', amount: 80));
      await store.commerce.postExpense('w05-cancel-denied', paidInCash:false);
      final actor=store.security.activeUser!;
      await store.security.applySessionUser(activeUser:actor.copyWith(deniedPermissions:<String>{AppPermission.expensesManage,AppPermission.expensesCancel}),currentRole:'Admin',permissions:Set<String>.from(AppPermission.all),rememberLogin:true);
      await expectLater(store.commerce.cancelExpense('w05-cancel-denied',reason:'denied'),throwsStateError);
      expect(store.commerce.expenses.singleWhere((e)=>e.id=='w05-cancel-denied').isPosted,isTrue);
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-cancel-denied' AND status='posted'"),1);
    });

    test('[AUD-T01C-W05-058] concurrent posted cancellations retain one inverse journal', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-cancel-race', amount: 80));
      await store.commerce.postExpense('w05-cancel-race',paidInCash:false);
      await Future.wait(<Future<void>>[
        store.commerce.cancelExpense('w05-cancel-race',reason:'race A'),
        store.commerce.cancelExpense('w05-cancel-race',reason:'race B'),
      ]);
      expect(await _rows('journal_entries', "reversed_entry_id IN (SELECT id FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-cancel-race') AND status='posted'"),1);
      expect(store.commerce.expenses.singleWhere((e)=>e.id=='w05-cancel-race').isCancelled,isTrue);
    });

    test('[AUD-T01C-W05-059] posted cancellation publishes its local expense sync event', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-cancel-sync', amount: 80));
      await store.commerce.postExpense('w05-cancel-sync',paidInCash:false);
      await store.commerce.cancelExpense('w05-cancel-sync',reason:'sync cancel');
      expect(store.sync.changes.where((c)=>c.entityType=='expense'&&c.entityId=='w05-cancel-sync').map((c)=>c.operation),contains('cancel'));
      expect(await _rows('expenses', "id='w05-cancel-sync' AND expense_status='Cancelled'"),1);
    });

    test('[AUD-T01C-W05-060] cancelling a posted credit expense writes an equal and opposite journal', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-cancel-math', amount: 80));
      await store.commerce.postExpense('w05-cancel-math',paidInCash:false);
      await store.commerce.cancelExpense('w05-cancel-math',reason:'amount oracle');
      final inverse=await SqliteMigrationManager.database!.customSelect("SELECT jl.debit,jl.credit FROM journal_lines jl JOIN journal_entries je ON je.id=jl.entry_id WHERE je.reversed_entry_id IN (SELECT id FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-cancel-math') AND je.status='posted'").get();
      expect(inverse.fold<double>(0,(s,r)=>s+(r.data['debit'] as num).toDouble()),80);
      expect(inverse.fold<double>(0,(s,r)=>s+(r.data['credit'] as num).toDouble()),80);
    });

    test('[AUD-T01C-W05-061] posted expense edit publishes the dedicated posted edit sync operation', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-edit-sync', amount: 80));
      await store.commerce.postExpense('w05-edit-sync',paidInCash:false);
      await store.commerce.editPostedExpense(expenseId:'w05-edit-sync',expectedVersion:1,amount:95);
      expect(store.sync.changes.where((c)=>c.entityType=='expense'&&c.entityId=='w05-edit-sync').map((c)=>c.operation),contains('posted_edit'));
      expect(await _rows('expenses', "id='w05-edit-sync' AND version=2 AND amount=95"),1);
    });

    test('[AUD-T01C-W05-062] failed draft edit keeps the persisted prior amount unchanged', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-update-fail', amount: 80));
      await SqliteMigrationManager.database!.customStatement('''CREATE TRIGGER w05_abort_draft_edit BEFORE UPDATE ON expenses
        WHEN OLD.id='w05-update-fail' BEGIN SELECT RAISE(ABORT,'W05 injected draft edit failure'); END;''');
      await expectLater(store.commerce.addOrUpdateExpense(_draft(store, 'w05-update-fail', amount: 95)),throwsA(anything));
      expect(await _rows('expenses', "id='w05-update-fail' AND expense_status='Draft' AND amount=80"),1);
    });

    test('[AUD-T01C-W05-063] failed draft deletion leaves original row active and no delete sync event', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-delete-fail'));
      final database = SqliteMigrationManager.database!;
      final versionBefore = await database.customSelect(
        "SELECT version FROM expenses WHERE id='w05-delete-fail'",
      ).getSingle();
      await database.customStatement('''CREATE TEMP TRIGGER w05_abort_draft_delete_sync
        BEFORE INSERT ON sync_events
        WHEN NEW.entity_type='expense' AND NEW.entity_id='w05-delete-fail'
          AND NEW.operation='delete'
        BEGIN SELECT RAISE(ABORT,'W05 injected draft delete outbox failure'); END;''');
      await expectLater(store.commerce.deleteDraftExpense('w05-delete-fail'),throwsA(anything));
      expect(await _rows('expenses', "id='w05-delete-fail' AND deleted_at='' AND expense_status='Draft'"),1);
      expect(store.sync.changes.where((c)=>c.entityType=='expense'&&c.entityId=='w05-delete-fail').map((c)=>c.operation),isNot(contains('delete')));
      expect(await _rows('sync_events', "entity_type='expense' AND entity_id='w05-delete-fail' AND operation='delete'"),0);
      expect(await _rows('pending_sync_changes', "entity_type='expense' AND entity_id='w05-delete-fail' AND operation='delete'"),0);
      expect(await _rows('sync_queue', "change_id IN (SELECT id FROM sync_events WHERE entity_type='expense' AND entity_id='w05-delete-fail' AND operation='delete')"),0);
      expect(store.commerce.expenses.singleWhere((e)=>e.id=='w05-delete-fail').isDeleted,isFalse);
      await database.customStatement('DROP TRIGGER w05_abort_draft_delete_sync');
      await store.commerce.deleteDraftExpense('w05-delete-fail');
      final versionAfterDelete = await database.customSelect(
        "SELECT version FROM expenses WHERE id='w05-delete-fail'",
      ).getSingle();
      await store.commerce.deleteDraftExpense('w05-delete-fail');
      final versionAfterReplay = await database.customSelect(
        "SELECT version FROM expenses WHERE id='w05-delete-fail'",
      ).getSingle();
      expect(versionAfterDelete.read<int>('version'), greaterThan(versionBefore.read<int>('version')));
      expect(versionAfterReplay.read<int>('version'), versionAfterDelete.read<int>('version'));
      expect(await _rows('sync_events', "entity_type='expense' AND entity_id='w05-delete-fail' AND operation='delete'"),1);
    });

    test('[AUD-T01C-W05-064] deleting a draft records its local sync operation without financial reversal', () async {
      await store.commerce.addOrUpdateExpense(_draft(store, 'w05-delete-sync'));
      await store.commerce.deleteDraftExpense('w05-delete-sync');
      expect(store.sync.changes.where((c)=>c.entityType=='expense'&&c.entityId=='w05-delete-sync').map((c)=>c.operation),contains('delete'));
      expect(await _rows('journal_entries', "reference_type='expense' AND reference_id='w05-delete-sync'"),0);
      expect(await _rows('cash_ledger_transactions', "reference_type='expense' AND reference_id='w05-delete-sync'"),0);
    });

    test('[AUD-T01C-W05-072] edit draft permission denial preserves the original value', () async {
      await store.commerce.addOrUpdateExpense(_draft(store,'w05-edit-draft-denied',amount:80));
      final actor=store.security.activeUser!;
      await store.security.applySessionUser(activeUser:actor.copyWith(deniedPermissions:<String>{AppPermission.expensesManage}),currentRole:'Admin',permissions:Set<String>.from(AppPermission.all),rememberLogin:true);
      await expectLater(store.commerce.addOrUpdateExpense(_draft(store,'w05-edit-draft-denied',amount:95)),throwsStateError);
      expect(await _rows('expenses',"id='w05-edit-draft-denied' AND expense_status='Draft' AND amount=80"),1);
    });

    test('[AUD-T01C-W05-073] expense refund permission denial leaves no refund transaction', () async {
      final actor=store.security.activeUser!;
      await store.security.applySessionUser(activeUser:actor.copyWith(deniedPermissions:<String>{AppPermission.expensesManage}),currentRole:'Admin',permissions:Set<String>.from(AppPermission.all),rememberLogin:true);
      await expectLater(store.commerce.refundExpenseCash(expenseId:'w05-denied-refund',amount:10),throwsStateError);
      expect(await _rows('cash_ledger_transactions',"type='expense_refund' AND reference_id LIKE 'w05-denied-refund:%'"),0);
      expect(await _rows('journal_entries',"reference_type='expense_refund' AND reference_id LIKE 'w05-denied-refund:%'"),0);
    });

    test('[AUD-T01C-W05-074] retrying a concurrent identical bulk batch leaves only one posted set', () async {
      final batch=<Expense>[_draft(store,'w05-bulk-race-a',amount:12),_draft(store,'w05-bulk-race-b',amount:18)];
      Future<bool> post() async { try { await store.commerce.createAndPostExpensesBulk(batch); return true; } on StateError { return false; } }
      final results=await Future.wait(<Future<bool>>[post(),post()]);
      expect(results.where((ok)=>ok).length,1);
      expect(await _rows('expenses',"id IN ('w05-bulk-race-a','w05-bulk-race-b') AND expense_status='Posted'"),2);
      expect(await _rows('journal_entries',"reference_type='expense' AND reference_id IN ('w05-bulk-race-a','w05-bulk-race-b') AND status='posted'"),2);
    });

    test('[AUD-T01C-W05-078] editing a draft leaves cash and accounting modules unchanged', () async {
      await store.commerce.addOrUpdateExpense(_draft(store,'w05-edit-cross-module',amount:80));
      await store.commerce.addOrUpdateExpense(_draft(store,'w05-edit-cross-module',amount:95));
      expect(await _rows('journal_entries',"reference_type='expense' AND reference_id='w05-edit-cross-module'"),0);
      expect(await _rows('cash_operations',"idempotency_key LIKE 'expense:w05-edit-cross-module%'"),0);
      expect(await _rows('cash_ledger_transactions',"reference_type='expense' AND reference_id='w05-edit-cross-module'"),0);
      expect(await _rows('expenses',"id='w05-edit-cross-module' AND amount=95"),1);
    });

    test('[AUD-T01C-W05-079] deleting an unposted draft has no reversal record', () async {
      await store.commerce.addOrUpdateExpense(_draft(store,'w05-draft-no-reverse'));
      await store.commerce.deleteDraftExpense('w05-draft-no-reverse');
      expect(await _rows('journal_entries',"reversed_entry_id IN (SELECT id FROM journal_entries WHERE reference_type='expense' AND reference_id='w05-draft-no-reverse')"),0);
      expect(await _rows('account_transactions',"reference_id='w05-draft-no-reverse' AND transaction_type IN ('cancel','paymentReversal')"),0);
      expect(await _rows('cash_ledger_transactions',"reference_type='expense' AND reference_id='w05-draft-no-reverse'"),0);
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
