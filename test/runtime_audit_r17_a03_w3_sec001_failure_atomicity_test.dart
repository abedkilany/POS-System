import 'dart:convert';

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

Future<String?> _durableLocalValue(String key) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT value FROM local_key_values WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).get();
  return rows.isEmpty ? null : rows.single.data['value'] as String?;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R17-A03-W3-SEC-001-FA-01 '
    'admin insert abort restores setup identity preimage',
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

      final store = AppStore();
      try {
        await store.runtime.initialize();
        final identityBefore = store.runtime.identity;
        final durableIdentityBefore =
            LocalDatabaseService.getString('app_identity_v1');
        final sqliteIdentityBefore =
            await _durableLocalValue('app_identity_v1');
        final transportStateBefore = LocalDatabaseService.getString(
          'host_authoritative_sync_device_state_v1',
        );
        final sqliteTransportStateBefore = await _durableLocalValue(
          'host_authoritative_sync_device_state_v1',
        );
        final usersBefore = await BusinessSqliteStore.readUsers(database);
        final rolesBefore = await BusinessSqliteStore.readRoles(database);
        final queueBefore = await SyncSqliteStore.readSyncQueueJson(database);
        final changesBefore = await SyncSqliteStore.readSyncChangesJson(database);
        final syncEventsBefore = await _rowCount('sync_events');
        final pendingChangesBefore = await _rowCount('pending_sync_changes');
        final activeUserBefore = store.security.activeUser;

        await database.customStatement('''
          CREATE TEMP TRIGGER r17_a03_w3_reject_bootstrap_user
          BEFORE INSERT ON app_users
          WHEN NEW.username = 'r17_a03_w3_admin'
          BEGIN
            SELECT RAISE(ABORT, 'injected R17 A03 W3 bootstrap failure');
          END
        ''');
        try {
          await expectLater(
            store.security.completeInitialAdminSetup(
              fullName: 'R17 A03 W3 Admin',
              username: 'r17_a03_w3_admin',
              password: 'R17A03W3Pass123',
              requestId: 'AUD-T01C-R17-A03-W3-SEC-001-FA-01',
            ),
            throwsA(
              predicate<Object>(
                (error) => error
                    .toString()
                    .contains('injected R17 A03 W3 bootstrap failure'),
              ),
            ),
          );
        } finally {
          await database.customStatement(
            'DROP TRIGGER IF EXISTS r17_a03_w3_reject_bootstrap_user',
          );
        }

        // Identity, roles, users, and default catalog seeding are one local
        // transaction. An admin row failure restores both runtime and storage
        // identity projections along with the role/user preimages.
        expect(store.runtime.identity.toJson(), identityBefore.toJson());
        final durableIdentityAfter =
            LocalDatabaseService.getString('app_identity_v1');
        expect(durableIdentityAfter, durableIdentityBefore);
        expect(await _durableLocalValue('app_identity_v1'), sqliteIdentityBefore);
        expect(jsonDecode(durableIdentityAfter!), identityBefore.toJson());
        expect(
          LocalDatabaseService.getString(
            'host_authoritative_sync_device_state_v1',
          ),
          transportStateBefore,
        );
        expect(
          await _durableLocalValue('host_authoritative_sync_device_state_v1'),
          sqliteTransportStateBefore,
        );
        expect(store.security.users, isEmpty);
        expect(store.security.activeUser, activeUserBefore);
        expect(activeUserBefore, isNull);
        expect(await BusinessSqliteStore.readUsers(database), usersBefore);
        expect(await BusinessSqliteStore.readRoles(database), rolesBefore);
        expect(await SyncSqliteStore.readSyncQueueJson(database), queueBefore);
        expect(await SyncSqliteStore.readSyncChangesJson(database), changesBefore);
        expect(await _rowCount('sync_events'), syncEventsBefore);
        expect(await _rowCount('pending_sync_changes'), pendingChangesBefore);
      } finally {
        await store.runtime.prepareForShutdown();
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
      }
    },
  );
}
