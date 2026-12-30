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

  test('SEC-007 stable create intent replays once and distinct intent creates separately', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const role = UserRole(
      id: '', name: 'R17 Replay Role', permissions: {AppPermission.salesView});
    Future<void> create(AppStore target, String requestId) async {
      await _authorize(target);
      await target.security.addOrUpdateRole(role, createRequestId: requestId);
    }
    Future<List<Map<String, Object?>>> events() async =>
      (await db.customSelect(
        "SELECT entity_id, operation FROM sync_events WHERE entity_type = 'role' AND entity_id IN (SELECT id FROM user_roles WHERE name = 'R17 Replay Role')",
      ).get()).map((row) => row.data).toList();
    Future<List<UserRole>> roles() => BusinessSqliteStore.readRoles(db);

    await create(store, 'r17-role-create-intent');
    final original = (await roles()).singleWhere((item) => item.name == role.name);
    final firstEvents = await events();
    expect(firstEvents, hasLength(1));
    expect(firstEvents.single['operation'], 'create');
    final firstAudit = await db.customSelect(
      "SELECT * FROM audit_logs WHERE entity_type = 'role' AND entity_id = ? AND action = 'create'",
      variables: <Variable<Object>>[Variable<String>(original.id)],
    ).get();
    expect(firstAudit, hasLength(1));

    await create(store, 'r17-role-create-intent');
    expect((await roles()).where((item) => item.id == original.id), hasLength(1));
    expect(await events(), firstEvents);
    await _authorize(store);
    await expectLater(
      store.security.addOrUpdateRole(
        role.copyWith(name: 'Changed payload'),
        createRequestId: 'r17-role-create-intent',
      ),
      throwsStateError,
    );
    expect(await events(), firstEvents);

    await store.runtime.prepareForShutdown();
    // The fixture retains ownership of the original store until tearDown.
    final reopened = AppStore();
    await reopened.runtime.initialize();
    await reopened.runtime.ensureHeavyDataLoaded(failOnError: true);
    await create(reopened, 'r17-role-create-intent');
    expect((await roles()).where((item) => item.id == original.id), hasLength(1));
    expect(await events(), firstEvents);
    final reopenedAudit = await db.customSelect(
      "SELECT * FROM audit_logs WHERE entity_type = 'role' AND entity_id = ? AND action = 'create'",
      variables: <Variable<Object>>[Variable<String>(original.id)],
    ).get();
    expect(reopenedAudit.map((row) => row.data).toList(),
        firstAudit.map((row) => row.data).toList());

    await create(reopened, 'r17-role-create-distinct-intent');
    final distinct = (await roles()).where((item) => item.name == role.name).toList();
    expect(distinct, hasLength(2));
    expect(distinct.map((item) => item.id).toSet(), hasLength(2));
    expect(await events(), hasLength(2));
    await reopened.runtime.prepareForShutdown();
    reopened.dispose();
  });
}
