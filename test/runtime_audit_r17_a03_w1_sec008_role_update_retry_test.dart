import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _authorize(AppStore store) async {
  await store.security.authorizeSensitiveAction(
    action: SensitiveAction.rolesManage, password: 'OwnerPass123');
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('SEC-008 same role edit request replays without duplicate event', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const initial = UserRole(
      id: 'r17-sec008-role', name: 'Before',
      permissions: {AppPermission.salesView});
    await _authorize(store);
    await store.security.addOrUpdateRole(initial);
    final edited = initial.copyWith(
      name: 'After', permissions: {AppPermission.salesView, AppPermission.salesCreate});

    Future<void> update(AppStore target, UserRole role, String requestId) async {
      await _authorize(target);
      await target.security.addOrUpdateRole(role, updateRequestId: requestId);
    }
    Future<List<Map<String, Object?>>> events() async =>
      (await db.customSelect(
        "SELECT operation, payload_json FROM sync_events WHERE entity_type = 'role' AND entity_id = ? AND operation = 'update'",
        variables: <Variable<Object>>[Variable<String>(initial.id)],
      ).get()).map((row) => row.data).toList();

    await update(store, edited, 'r17-role-edit-intent');
    final firstEvents = await events();
    expect(firstEvents, hasLength(1));
    expect(store.security.roleById(initial.id)!.name, 'After');
    final firstAudit = await db.customSelect(
      "SELECT * FROM audit_logs WHERE entity_type = 'role' AND entity_id = ? AND action = 'update'",
      variables: <Variable<Object>>[Variable<String>(initial.id)],
    ).get();
    expect(firstAudit, hasLength(1));

    await update(store, edited, 'r17-role-edit-intent');
    expect(await events(), firstEvents);
    await _authorize(store);
    await expectLater(
      store.security.addOrUpdateRole(
        edited.copyWith(name: 'Different payload'),
        updateRequestId: 'r17-role-edit-intent',
      ),
      throwsStateError,
    );
    expect(await events(), firstEvents);

    await store.runtime.prepareForShutdown();
    // The fixture retains ownership of the original store until tearDown.
    final reopened = AppStore();
    await reopened.runtime.initialize();
    await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);
    await update(reopened, edited, 'r17-role-edit-intent');
    expect((await BusinessSqliteStore.readRoles(db))
        .singleWhere((item) => item.id == initial.id).name, 'After');
    expect(await events(), firstEvents);
    final reopenedAudit = await db.customSelect(
      "SELECT * FROM audit_logs WHERE entity_type = 'role' AND entity_id = ? AND action = 'update'",
      variables: <Variable<Object>>[Variable<String>(initial.id)],
    ).get();
    expect(reopenedAudit.map((row) => row.data).toList(),
        firstAudit.map((row) => row.data).toList());

    await update(reopened, edited.copyWith(name: 'Intentional later edit'),
        'r17-role-edit-new-intent');
    expect(await events(), hasLength(2));
    await reopened.runtime.prepareForShutdown();
    reopened.dispose();
  });
}
