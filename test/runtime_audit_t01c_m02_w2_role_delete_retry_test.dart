import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-SEC-009 replayed role deletion has no duplicate durable effects',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const role = UserRole(
        id: 'm02-w2-replayed-role-delete',
        name: 'M02 W2 Replayed Role Delete',
        permissions: <String>{AppPermission.salesView},
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(role);
      expect(
        store.security.roleById(role.id)?.name,
        role.name,
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );

      final db = SqliteMigrationManager.database!;
      await store.security.deleteRole(role.id);
      final firstDelete = await db.customSelect(
        'SELECT operation, payload_json FROM pending_sync_changes '
        'WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          Variable<String>('role'),
          Variable<String>(role.id),
        ],
      ).get();
      expect(firstDelete, hasLength(1));

      await expectLater(
        store.security.deleteRole(role.id),
        throwsA(isA<StateError>()),
      );
      final afterReplay = await db.customSelect(
        'SELECT operation, payload_json FROM pending_sync_changes '
        'WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          Variable<String>('role'),
          Variable<String>(role.id),
        ],
      ).get();
      expect(afterReplay, hasLength(1));
      expect(afterReplay.single.read<String>('operation'), 'delete');
      expect(
        afterReplay.single.read<String>('payload_json'),
        firstDelete.single.read<String>('payload_json'),
      );
      expect(store.security.roleById(role.id), isNull);
      expect(
        (await BusinessSqliteStore.readRoles(db))
            .any((item) => item.id == role.id),
        isFalse,
      );
    },
  );

  test(
    'AUD-T01C-M02-W2-SEC-009 concurrent role deletion produces one durable delete',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const role = UserRole(
        id: 'm02-w2-concurrent-role-delete',
        name: 'M02 W2 Concurrent Role Delete',
        permissions: <String>{AppPermission.salesView},
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(role);
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );

      Future<Object?> attemptDelete() async {
        try {
          await store.security.deleteRole(role.id);
          return null;
        } catch (error) {
          return error;
        }
      }

      final outcomes = await Future.wait<Object?>(<Future<Object?>>[
        attemptDelete(),
        attemptDelete(),
      ]);
      expect(outcomes.where((outcome) => outcome == null), hasLength(1));
      expect(outcomes.whereType<StateError>(), hasLength(1));
      expect(store.security.roleById(role.id), isNull);
      final db = SqliteMigrationManager.database!;
      expect(
        (await BusinessSqliteStore.readRoles(db))
            .any((item) => item.id == role.id),
        isFalse,
      );
      final syncRows = await db.customSelect(
        'SELECT operation, payload_json FROM pending_sync_changes '
        'WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          Variable<String>('role'),
          Variable<String>(role.id),
        ],
      ).get();
      expect(syncRows, hasLength(1));
      expect(syncRows.single.read<String>('operation'), 'delete');
      final payload = syncRows.single.read<String>('payload_json');
      expect(payload, contains(role.id));
      expect(payload, contains(role.name));
    },
  );

  test(
    'AUD-T01C-M02-W2-SEC-009 restricted actor cannot delete a role',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const role = UserRole(
        id: 'm02-w2-denied-role-delete',
        name: 'M02 W2 Denied Role Delete',
        permissions: <String>{AppPermission.salesView},
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(role);
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w2-role-delete-viewer',
          fullName: 'M02 W2 Viewer',
          username: 'm02_w2_role_delete_viewer',
          passwordHash: '',
          roleId: 'viewer',
        ),
        currentRole: 'viewer',
        permissions: const <String>{},
        rememberLogin: false,
      );

      await expectLater(
        store.security.deleteRole(role.id),
        throwsA(isA<StateError>()),
      );
      expect(store.security.roleById(role.id)?.name, role.name);
      expect(
        (await BusinessSqliteStore.readRoles(SqliteMigrationManager.database!))
            .any((item) => item.id == role.id),
        isTrue,
      );
      expect(
        await SqliteMigrationManager.database!.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events "
          "WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'",
          variables: <Variable<Object>>[Variable<String>(role.id)],
        ).getSingle().then((row) => row.read<int>('n')),
        0,
      );
    },
  );

  test(
    'AUD-T01C-M02-W2-SEC-009 failed durable deletion leaves cache and memory outbox divergent',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const role = UserRole(
        id: 'm02-w2-failed-role-delete',
        name: 'M02 W2 Failed Role Delete',
        permissions: <String>{AppPermission.salesView},
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(role);
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      final db = SqliteMigrationManager.database!;
      final deleteEventsBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(role.id)],
      ).getSingle();
      await db.customStatement('''
        CREATE TEMP TRIGGER m02_w2_reject_role_tombstone
        BEFORE UPDATE OF deleted_at ON user_roles
        WHEN OLD.id = '${role.id}' AND NEW.deleted_at <> ''
        BEGIN SELECT RAISE(ABORT, 'M02 W2 injected role delete failure'); END
      ''');
      try {
        await expectLater(
          store.security.deleteRole(role.id),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('M02 W2 injected role delete failure'))),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS m02_w2_reject_role_tombstone',
        );
      }

      expect(store.security.roleById(role.id), isNull);
      expect(
        (await BusinessSqliteStore.readRoles(db))
            .any((item) => item.id == role.id),
        isTrue,
      );
      final cachedDelete = store.sync.changes.singleWhere(
        (change) =>
            change.entityType == 'role' &&
            change.entityId == role.id &&
            change.operation == 'delete',
      );
      expect(cachedDelete.payload['id'], role.id);
      final deleteEventsAfter = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(role.id)],
      ).getSingle();
      expect(deleteEventsAfter.read<int>('n'), deleteEventsBefore.read<int>('n'));
    },
  );
}
