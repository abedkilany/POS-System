import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-009-FA-01 role delete persistence failure compares raw row and outbox',
    () async {
      final AppStore store = await support.readyPhase5SqliteStore();
      const role = UserRole(
        id: 'm02-w1-failed-role-delete',
        name: 'M02 W1 Failure Role',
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

      final database = SqliteMigrationManager.database!;
      final roleBefore = await database.customSelect(
        'SELECT id, name, deleted_at FROM user_roles WHERE id = ?',
        variables: const <Variable<Object>>[
          Variable<String>('m02-w1-failed-role-delete'),
        ],
      ).getSingle();
      final durableDeleteEventsBefore = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'",
        variables: const <Variable<Object>>[
          Variable<String>('m02-w1-failed-role-delete'),
        ],
      ).getSingle();
      const trigger = 'w1_reject_role_delete_raw_postimage';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE UPDATE OF deleted_at ON user_roles
        WHEN OLD.id = 'm02-w1-failed-role-delete' AND NEW.deleted_at <> OLD.deleted_at
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 role delete persistence failure');
        END
      ''');

      try {
        await expectLater(store.security.deleteRole(role.id), throwsA(anything));
        expect(store.security.roleById(role.id), isNull);
        final staged = store.sync.pendingChanges
            .where((change) =>
                change.entityType == 'role' &&
                change.entityId == role.id &&
                change.operation == 'delete')
            .toList(growable: false);
        expect(staged, hasLength(1));

        final roleAfter = await database.customSelect(
          'SELECT id, name, deleted_at FROM user_roles WHERE id = ?',
          variables: <Variable<Object>>[Variable<String>(role.id)],
        ).getSingle();
        expect(roleAfter.read<String>('id'), roleBefore.read<String>('id'));
        expect(roleAfter.read<String>('name'), roleBefore.read<String>('name'));
        expect(roleAfter.read<String>('deleted_at'), isEmpty);
        final durableDeleteEventsAfter = await database.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events "
          "WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'",
          variables: <Variable<Object>>[Variable<String>(role.id)],
        ).getSingle();
        expect(
          durableDeleteEventsAfter.read<int>('n'),
          durableDeleteEventsBefore.read<int>('n'),
        );
        final durablePending = await database.customSelect(
          "SELECT COUNT(*) AS n FROM pending_sync_changes "
          "WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'",
          variables: <Variable<Object>>[Variable<String>(role.id)],
        ).getSingle();
        expect(durablePending.read<int>('n'), 0);
        final durableQueue = await database.customSelect(
          'SELECT COUNT(*) AS n FROM sync_queue WHERE change_id = ?',
          variables: <Variable<Object>>[Variable<String>(staged.single.id)],
        ).getSingle();
        expect(durableQueue.read<int>('n'), 0);
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }

      await store.runtime.reloadAllAfterDatabaseChange();
      expect(store.security.roleById(role.id)?.name, role.name);
      expect(
        store.sync.pendingChanges.where((change) =>
            change.entityType == 'role' &&
            change.entityId == role.id &&
            change.operation == 'delete'),
        isEmpty,
      );
    },
  );
}
