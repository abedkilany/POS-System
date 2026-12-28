import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _authorizeUsersManage(AppStore store) async {
  expect(
    await store.security.authorizeSensitiveAction(
      action: SensitiveAction.usersManage,
      password: 'OwnerPass123',
    ),
    isTrue,
  );
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R12-A03-W2-SEC-006-FAILURE failed user delete preserves visible, '
    'durable, and sync preimages',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      const user = AppUser(
        id: 'r12-a03-w2-sec006-user',
        fullName: 'R12 A03 W2 SEC006',
        username: 'r12_a03_w2_sec006',
        passwordHash: '',
        roleId: 'admin',
      );
      try {
        await _authorizeUsersManage(store);
        await store.security.addOrUpdateUser(
          user,
          password: 'R12A03W2Sec006Pass123',
        );
        final usersBefore = store.security.users.toList(growable: false);
        final durableUsersBefore =
            await BusinessSqliteStore.readUsers(database);
        final syncChangesBefore =
            LocalDatabaseService.getString('sync_changes_v1');
        final userDeleteChangeIdsBefore = store.sync.changes
            .where((change) =>
                change.entityType == 'user' &&
                change.entityId == user.id &&
                change.operation == 'delete')
            .map((change) => change.id)
            .toList(growable: false);
        final durableDeleteEventsBefore = (await database.customSelect(
          '''
            SELECT COUNT(*) AS row_count FROM sync_events
            WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'
          ''',
          variables: <Variable<Object>>[Variable<String>(user.id)],
        ).getSingle()).read<int>('row_count');
        final durableDeleteChangesBefore = (await database.customSelect(
          '''
            SELECT COUNT(*) AS row_count FROM pending_sync_changes
            WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'
          ''',
          variables: <Variable<Object>>[Variable<String>(user.id)],
        ).getSingle()).read<int>('row_count');
        final durableQueueRowsBefore = (await database.customSelect(
          'SELECT COUNT(*) AS row_count FROM sync_queue',
        ).getSingle()).read<int>('row_count');

        await database.customStatement('''
          CREATE TEMP TRIGGER r12_a03_w2_reject_user_delete
          BEFORE DELETE ON app_users
          WHEN OLD.id = 'r12-a03-w2-sec006-user'
          BEGIN
            SELECT RAISE(ABORT, 'injected R12 A03 W2 delete persistence failure');
          END
        ''');
        try {
          await expectLater(
            store.security.deleteUser(user.id),
            throwsA(
              predicate<Object>(
                (error) => error
                    .toString()
                    .contains('injected R12 A03 W2 delete persistence failure'),
              ),
            ),
          );
        } finally {
          await database.customStatement(
            'DROP TRIGGER IF EXISTS r12_a03_w2_reject_user_delete',
          );
        }

        expect(store.security.users, usersBefore);
        expect(await BusinessSqliteStore.readUsers(database), durableUsersBefore);
        expect(
          store.security.users.where((item) => item.id == user.id),
          hasLength(1),
        );
        expect(
          LocalDatabaseService.getString('sync_changes_v1'),
          syncChangesBefore,
        );
        expect(
          store.sync.changes
              .where((change) =>
                  change.entityType == 'user' &&
                  change.entityId == user.id &&
                  change.operation == 'delete')
              .map((change) => change.id)
              .toList(growable: false),
          userDeleteChangeIdsBefore,
        );
        expect(
          (await database.customSelect(
            '''
              SELECT COUNT(*) AS row_count FROM sync_events
              WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'
            ''',
            variables: <Variable<Object>>[Variable<String>(user.id)],
          ).getSingle()).read<int>('row_count'),
          durableDeleteEventsBefore,
        );
        expect(
          (await database.customSelect(
            '''
              SELECT COUNT(*) AS row_count FROM pending_sync_changes
              WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'
            ''',
            variables: <Variable<Object>>[Variable<String>(user.id)],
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
