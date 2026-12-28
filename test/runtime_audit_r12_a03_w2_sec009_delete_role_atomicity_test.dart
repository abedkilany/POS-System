import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _authorizeRolesManage(AppStore store) async {
  expect(
    await store.security.authorizeSensitiveAction(
      action: SensitiveAction.rolesManage,
      password: 'OwnerPass123',
    ),
    isTrue,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R12-A03-W2-SEC-009-FAILURE failed role delete preserves visible, '
    'durable, and sync preimages',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      const role = UserRole(
        id: 'r12-a03-w2-sec009-role',
        name: 'R12 A03 W2 SEC009',
        permissions: <String>{AppPermission.salesView},
      );
      try {
        await _authorizeRolesManage(store);
        await store.security.addOrUpdateRole(role);
        final rolesBefore = store.security.roles.toList(growable: false);
        final durableRolesBefore =
            await BusinessSqliteStore.readRoles(database);
        final syncChangesBefore =
            LocalDatabaseService.getString('sync_changes_v1');
        final roleDeleteChangeIdsBefore = store.sync.changes
            .where((change) =>
                change.entityType == 'role' &&
                change.entityId == role.id &&
                change.operation == 'delete')
            .map((change) => change.id)
            .toList(growable: false);
        final durableDeleteEventsBefore = (await database.customSelect(
          '''
            SELECT COUNT(*) AS row_count FROM sync_events
            WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'
          ''',
          variables: <Variable<Object>>[Variable<String>(role.id)],
        ).getSingle()).read<int>('row_count');
        final durableDeleteChangesBefore = (await database.customSelect(
          '''
            SELECT COUNT(*) AS row_count FROM pending_sync_changes
            WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'
          ''',
          variables: <Variable<Object>>[Variable<String>(role.id)],
        ).getSingle()).read<int>('row_count');
        final durableQueueRowsBefore = (await database.customSelect(
          'SELECT COUNT(*) AS row_count FROM sync_queue',
        ).getSingle()).read<int>('row_count');

        await database.customStatement('''
          CREATE TEMP TRIGGER r12_a03_w2_reject_role_delete
          BEFORE DELETE ON user_roles
          WHEN OLD.id = 'r12-a03-w2-sec009-role'
          BEGIN
            SELECT RAISE(ABORT, 'injected R12 A03 W2 role-delete failure');
          END
        ''');
        try {
          await expectLater(
            store.security.deleteRole(role.id),
            throwsA(
              predicate<Object>(
                (error) => error
                    .toString()
                    .contains('injected R12 A03 W2 role-delete failure'),
              ),
            ),
          );
        } finally {
          await database.customStatement(
            'DROP TRIGGER IF EXISTS r12_a03_w2_reject_role_delete',
          );
        }

        expect(store.security.roles, rolesBefore);
        expect(await BusinessSqliteStore.readRoles(database), durableRolesBefore);
        expect(store.security.roleById(role.id), isNotNull);
        expect(
          LocalDatabaseService.getString('sync_changes_v1'),
          syncChangesBefore,
        );
        expect(
          store.sync.changes
              .where((change) =>
                  change.entityType == 'role' &&
                  change.entityId == role.id &&
                  change.operation == 'delete')
              .map((change) => change.id)
              .toList(growable: false),
          roleDeleteChangeIdsBefore,
        );
        expect(
          (await database.customSelect(
            '''
              SELECT COUNT(*) AS row_count FROM sync_events
              WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'
            ''',
            variables: <Variable<Object>>[Variable<String>(role.id)],
          ).getSingle()).read<int>('row_count'),
          durableDeleteEventsBefore,
        );
        expect(
          (await database.customSelect(
            '''
              SELECT COUNT(*) AS row_count FROM pending_sync_changes
              WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'
            ''',
            variables: <Variable<Object>>[Variable<String>(role.id)],
          ).getSingle()).read<int>('row_count'),
          durableDeleteChangesBefore,
        );
        expect(
          (await database.customSelect(
            'SELECT COUNT(*) AS row_count FROM sync_queue',
          ).getSingle()).read<int>('row_count'),
          durableQueueRowsBefore,
        );
      } finally {
        await support.shutdownPhase5SqliteStoreForTesting();
      }
    },
  );
}
