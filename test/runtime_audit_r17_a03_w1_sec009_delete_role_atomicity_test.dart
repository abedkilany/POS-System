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

  test('SEC-009 late audit failure rolls back role delete and outbox', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const role = UserRole(
      id: 'r17-sec009-role', name: 'R17 Delete Role',
      permissions: {AppPermission.salesView});
    await _authorize(store);
    await store.security.addOrUpdateRole(role);
    await _authorize(store);

    final changesBefore = store.sync.changes.length;
    final queueBefore = store.sync.queue.length;
    final sequenceBefore = store.sync.sequence;
    final pendingBefore = (await db.customSelect(
      'SELECT COUNT(*) AS count FROM pending_sync_changes',
    ).get()).single.data['count'];

    await db.customStatement("""
      CREATE TEMP TRIGGER r17_sec009_audit_fail BEFORE INSERT ON audit_logs
      WHEN NEW.entity_type = 'role' AND NEW.entity_id = 'r17-sec009-role'
        AND NEW.action = 'delete'
      BEGIN SELECT RAISE(ABORT, 'r17 role late audit failure'); END
      """);
    try {
      await expectLater(store.security.deleteRole(role.id),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('r17 role late audit failure'))));
      expect(store.security.roleById(role.id), isNotNull);
      expect((await BusinessSqliteStore.readRoles(db))
          .any((item) => item.id == role.id), isTrue);
      final failedDeletes = await db.customSelect(
        "SELECT * FROM sync_events WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(role.id)],
      ).get();
      expect(failedDeletes, isEmpty);
      expect(store.sync.changes.length, changesBefore);
      expect(store.sync.queue.length, queueBefore);
      expect(store.sync.sequence, sequenceBefore);
      expect((await db.customSelect(
        'SELECT COUNT(*) AS count FROM pending_sync_changes',
      ).get()).single.data['count'], pendingBefore);
    } finally {
      await db.customStatement('DROP TRIGGER IF EXISTS r17_sec009_audit_fail');
    }

    await _authorize(store);
    await store.security.deleteRole(role.id);
    expect(store.security.roleById(role.id), isNull);
    expect((await BusinessSqliteStore.readRoles(db))
        .any((item) => item.id == role.id), isFalse);
    final deleteEvents = await db.customSelect(
      "SELECT * FROM sync_events WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'",
      variables: <Variable<Object>>[Variable<String>(role.id)],
    ).get();
    expect(deleteEvents, hasLength(1));
    final audit = await db.customSelect(
      "SELECT * FROM audit_logs WHERE entity_type = 'role' AND entity_id = ? AND action = 'delete'",
      variables: <Variable<Object>>[Variable<String>(role.id)],
    ).get();
    expect(audit, hasLength(1));
  });
}
