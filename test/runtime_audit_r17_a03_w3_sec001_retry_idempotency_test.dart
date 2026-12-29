import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/data/app_store.dart';

Future<int> _rowCount(String table) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS count FROM $table',
  ).get();
  return rows.single.data['count'] as int;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R17-A03-W3-SEC-001-RI-01 repeated setup request reuses its admin result',
    () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      const secureStorageChannel =
          MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      final secureStorage = <String, String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(secureStorageChannel, (call) async {
        switch (call.method) {
          case 'read':
            return secureStorage[call.arguments['key'] as String];
          case 'write':
            secureStorage[call.arguments['key'] as String] =
                call.arguments['value'] as String? ?? '';
            return null;
          case 'delete':
            secureStorage.remove(call.arguments['key'] as String);
            return null;
          case 'containsKey':
            return secureStorage.containsKey(call.arguments['key'] as String);
          case 'readAll':
            return secureStorage;
          case 'deleteAll':
            secureStorage.clear();
            return null;
          default:
            return null;
        }
      });

      LocalDatabaseService.clearInMemoryStoreForTesting();
      await LocalDatabaseService.resetForTesting();
      await SqliteMigrationManager.initializeFreshSqlite();
      final database = SqliteMigrationManager.database!;
      await LocalDatabaseService.useSqliteDatabaseForTesting(database);
      await LocalDatabaseService.initialize();
      await database.initializeFoundation();

      var store = AppStore();
      try {
        await store.runtime.initialize();
        const requestId = 'AUD-T01C-R17-A03-W3-SEC-001-RETRY-01';
        const fullName = 'R17 A03 W3 Admin';
        const username = 'r17_a03_w3_admin';
        const password = 'R17A03W3Pass123';

        await store.security.completeInitialAdminSetup(
          fullName: fullName,
          username: username,
          password: password,
          requestId: requestId,
        );
        final identityAfterFirst = store.runtime.identity.toJson();
        final usersAfterFirst = await BusinessSqliteStore.readUsers(database);
        final rolesAfterFirst = await BusinessSqliteStore.readRoles(database);
        final userJsonAfterFirst = usersAfterFirst.single.toJson();
        final roleJsonAfterFirst =
            rolesAfterFirst.map((role) => role.toJson()).toList();
        final activeUserAfterFirst = store.security.activeUser;
        final activeUserIdAfterFirst =
            LocalDatabaseService.getString('active_user_v1');
        final rememberLoginAfterFirst =
            LocalDatabaseService.getString('remember_login_v1');
        final queueAfterFirst = await SyncSqliteStore.readSyncQueueJson(database);
        final changesAfterFirst =
            await SyncSqliteStore.readSyncChangesJson(database);
        final syncEventsAfterFirst = await _rowCount('sync_events');
        final pendingChangesAfterFirst = await _rowCount('pending_sync_changes');

        await store.runtime.prepareForShutdown();
        store.dispose();
        store = AppStore();
        await store.runtime.initialize();

        await store.security.completeInitialAdminSetup(
          fullName: fullName,
          username: username,
          password: password,
          requestId: requestId,
        );

        final usersAfterReplay = await BusinessSqliteStore.readUsers(database);
        expect(usersAfterReplay, hasLength(1));
        expect(usersAfterReplay.single.toJson(), userJsonAfterFirst);
        expect(
          (await BusinessSqliteStore.readRoles(database))
              .map((role) => role.toJson())
              .toList(),
          roleJsonAfterFirst,
        );
        expect(store.runtime.identity.toJson(), identityAfterFirst);
        expect(store.security.activeUser?.id, activeUserAfterFirst?.id);
        expect(
          LocalDatabaseService.getString('active_user_v1'),
          activeUserIdAfterFirst,
        );
        expect(
          LocalDatabaseService.getString('remember_login_v1'),
          rememberLoginAfterFirst,
        );
        expect(
          await SyncSqliteStore.readSyncQueueJson(database),
          queueAfterFirst,
        );
        expect(
          await SyncSqliteStore.readSyncChangesJson(database),
          changesAfterFirst,
        );
        expect(await _rowCount('sync_events'), syncEventsAfterFirst);
        expect(await _rowCount('pending_sync_changes'), pendingChangesAfterFirst);

        await expectLater(
          store.security.completeInitialAdminSetup(
            fullName: fullName,
            username: 'changed_admin',
            password: password,
            requestId: requestId,
          ),
          throwsStateError,
        );
        await expectLater(
          store.security.completeInitialAdminSetup(
            fullName: fullName,
            username: username,
            password: 'DifferentPass123',
            requestId: requestId,
          ),
          throwsStateError,
        );

        expect(
          (await BusinessSqliteStore.readUsers(database))
              .map((user) => user.toJson())
              .toList(),
          <Map<String, dynamic>>[userJsonAfterFirst],
        );
        expect(
          (await BusinessSqliteStore.readRoles(database))
              .map((role) => role.toJson())
              .toList(),
          roleJsonAfterFirst,
        );
        expect(store.runtime.identity.toJson(), identityAfterFirst);
        expect(store.security.activeUser?.id, activeUserAfterFirst?.id);
        expect(
          LocalDatabaseService.getString('active_user_v1'),
          activeUserIdAfterFirst,
        );
        expect(
          LocalDatabaseService.getString('remember_login_v1'),
          rememberLoginAfterFirst,
        );
        expect(await SyncSqliteStore.readSyncQueueJson(database), queueAfterFirst);
        expect(await SyncSqliteStore.readSyncChangesJson(database), changesAfterFirst);
        expect(await _rowCount('sync_events'), syncEventsAfterFirst);
        expect(await _rowCount('pending_sync_changes'), pendingChangesAfterFirst);
      } finally {
        await store.runtime.prepareForShutdown();
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
      }
    },
  );
}
