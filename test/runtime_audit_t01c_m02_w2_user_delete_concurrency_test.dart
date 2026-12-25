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

  test(
    'AUD-T01C-M02-W2-SEC-006 concurrent deletion produces one durable delete',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const target = AppUser(
        id: 'm02-w2-concurrent-delete',
        fullName: 'M02 W2 Concurrent Delete',
        username: 'm02_w2_concurrent_delete',
        passwordHash: '',
        roleId: 'admin',
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateUser(target, password: 'StaffPass123');
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );

      Future<Object?> attemptDelete() async {
        try {
          await store.security.deleteUser(target.id);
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
      expect(store.security.users.any((user) => user.id == target.id), isFalse);
      expect(
        (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
            .any((user) => user.id == target.id),
        isFalse,
      );
      final syncRows = await SqliteMigrationManager.database!.customSelect(
        'SELECT operation, payload_json FROM pending_sync_changes '
        'WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          Variable<String>('user'),
          Variable<String>(target.id),
        ],
      ).get();
      expect(syncRows, hasLength(1));
      expect(syncRows.single.read<String>('operation'), 'delete');
      final payload = jsonDecode(
        syncRows.single.read<String>('payload_json'),
      ) as Map<String, dynamic>;
      expect(payload['id'], target.id);
      expect(payload['username'], target.username);
    },
  );

  test(
    'AUD-T01C-M02-W2-SEC-006 replayed deletion has no duplicate durable effects',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const target = AppUser(
        id: 'm02-w2-replayed-delete',
        fullName: 'M02 W2 Replayed Delete',
        username: 'm02_w2_replayed_delete',
        passwordHash: '',
        roleId: 'admin',
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateUser(target, password: 'StaffPass123');
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );

      final db = SqliteMigrationManager.database!;
      await store.security.deleteUser(target.id);
      final firstDelete = await db.customSelect(
        'SELECT operation, payload_json FROM pending_sync_changes '
        'WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          Variable<String>('user'),
          Variable<String>(target.id),
        ],
      ).get();
      expect(firstDelete, hasLength(1));

      await expectLater(
        store.security.deleteUser(target.id),
        throwsA(isA<StateError>()),
      );
      final afterReplay = await db.customSelect(
        'SELECT operation, payload_json FROM pending_sync_changes '
        'WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          Variable<String>('user'),
          Variable<String>(target.id),
        ],
      ).get();
      expect(afterReplay, hasLength(1));
      expect(afterReplay.single.read<String>('operation'), 'delete');
      expect(
        afterReplay.single.read<String>('payload_json'),
        firstDelete.single.read<String>('payload_json'),
      );
      expect(store.security.users.any((user) => user.id == target.id), isFalse);
      expect(
        (await BusinessSqliteStore.readUsers(db))
            .any((user) => user.id == target.id),
        isFalse,
      );
    },
  );

  test(
    'AUD-T01C-M02-W2-SEC-006 restricted actor cannot delete a user',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const target = AppUser(
        id: 'm02-w2-denied-user-delete',
        fullName: 'M02 W2 Denied User Delete',
        username: 'm02_w2_denied_user_delete',
        passwordHash: '',
        roleId: 'admin',
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateUser(target, password: 'StaffPass123');
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w2-user-delete-viewer',
          fullName: 'M02 W2 Viewer',
          username: 'm02_w2_user_delete_viewer',
          passwordHash: '',
          roleId: 'viewer',
        ),
        currentRole: 'viewer',
        permissions: const <String>{},
        rememberLogin: false,
      );

      await expectLater(
        store.security.deleteUser(target.id),
        throwsA(isA<StateError>()),
      );
      expect(store.security.users.any((user) => user.id == target.id), isTrue);
      expect(
        (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
            .any((user) => user.id == target.id),
        isTrue,
      );
      expect(
        await SqliteMigrationManager.database!.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events "
          "WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'",
          variables: <Variable<Object>>[Variable<String>(target.id)],
        ).getSingle().then((row) => row.read<int>('n')),
        0,
      );
    },
  );

  test(
    'AUD-T01C-M02-W2-SEC-006 failed durable deletion leaves cache and memory outbox divergent',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const target = AppUser(
        id: 'm02-w2-failed-user-delete',
        fullName: 'M02 W2 Failed User Delete',
        username: 'm02_w2_failed_user_delete',
        passwordHash: '',
        roleId: 'admin',
      );
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateUser(target, password: 'StaffPass123');
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      final db = SqliteMigrationManager.database!;
      final deleteEventsBefore = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(target.id)],
      ).getSingle();
      await db.customStatement('''
        CREATE TEMP TRIGGER m02_w2_reject_user_tombstone
        BEFORE UPDATE OF deleted_at ON app_users
        WHEN OLD.id = '${target.id}' AND NEW.deleted_at <> ''
        BEGIN SELECT RAISE(ABORT, 'M02 W2 injected user delete failure'); END
      ''');
      try {
        await expectLater(
          store.security.deleteUser(target.id),
          throwsA(predicate<Object>((error) =>
              error.toString().contains('M02 W2 injected user delete failure'))),
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS m02_w2_reject_user_tombstone',
        );
      }

      expect(store.security.users.any((user) => user.id == target.id), isFalse);
      expect(
        (await BusinessSqliteStore.readUsers(db))
            .any((user) => user.id == target.id),
        isTrue,
      );
      final cachedDelete = store.sync.changes.singleWhere(
        (change) =>
            change.entityType == 'user' &&
            change.entityId == target.id &&
            change.operation == 'delete',
      );
      expect(cachedDelete.payload['username'], target.username);
      final deleteEventsAfter = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(target.id)],
      ).getSingle();
      expect(deleteEventsAfter.read<int>('n'), deleteEventsBefore.read<int>('n'));
    },
  );
}
