import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('SEC-006 late audit failure rolls back user, sync event, and cache', () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const user = AppUser(
      id: 'r17-sec006-user', username: 'r17_sec006',
      fullName: 'R17 Delete Target', passwordHash: '', roleId: 'admin');
    await store.security.authorizeSensitiveAction(
      action: SensitiveAction.usersManage, password: 'OwnerPass123');
    await store.security.addOrUpdateUser(user, password: 'DeletePass123');
    await store.security.authorizeSensitiveAction(
      action: SensitiveAction.usersManage, password: 'OwnerPass123');

    final changesBefore = store.sync.changes.length;
    final queueBefore = store.sync.queue.length;
    final sequenceBefore = store.sync.sequence;
    final pendingBefore = (await db.customSelect(
      'SELECT COUNT(*) AS count FROM pending_sync_changes',
    ).get()).single.data['count'];

    await db.customStatement("""
      CREATE TEMP TRIGGER r17_sec006_audit_fail BEFORE INSERT ON audit_logs
      WHEN NEW.entity_type = 'user' AND NEW.entity_id = 'r17-sec006-user'
        AND NEW.action = 'delete'
      BEGIN SELECT RAISE(ABORT, 'r17 late audit failure'); END
      """);
    try {
      await expectLater(store.security.deleteUser(user.id),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('r17 late audit failure'))));
      expect(store.security.users.any((item) => item.id == user.id), isTrue);
      expect((await BusinessSqliteStore.readUsers(db))
          .any((item) => item.id == user.id), isTrue);
      final failedDeleteEvents = await db.customSelect(
        "SELECT * FROM sync_events WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(user.id)],
      ).get();
      expect(failedDeleteEvents, isEmpty);
      expect(store.sync.changes.length, changesBefore);
      expect(store.sync.queue.length, queueBefore);
      expect(store.sync.sequence, sequenceBefore);
      expect((await db.customSelect(
        'SELECT COUNT(*) AS count FROM pending_sync_changes',
      ).get()).single.data['count'], pendingBefore);
    } finally {
      await db.customStatement('DROP TRIGGER IF EXISTS r17_sec006_audit_fail');
    }

    await store.security.authorizeSensitiveAction(
      action: SensitiveAction.usersManage, password: 'OwnerPass123');
    await store.security.deleteUser(user.id);
    expect(store.security.users.any((item) => item.id == user.id), isFalse);
    expect((await BusinessSqliteStore.readUsers(db))
        .any((item) => item.id == user.id), isFalse);
    final deleteEvents = await db.customSelect(
      "SELECT operation, payload_json FROM sync_events WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'",
      variables: <Variable<Object>>[Variable<String>(user.id)],
    ).get();
    expect(deleteEvents, hasLength(1));
    expect(jsonDecode(deleteEvents.single.data['payload_json'] as String)['username'],
        'r17_sec006');
    final audit = await db.customSelect(
      "SELECT * FROM audit_logs WHERE entity_type = 'user' AND entity_id = ? AND action = 'delete'",
      variables: <Variable<Object>>[Variable<String>(user.id)],
    ).get();
    expect(audit, hasLength(1));
  });
}
