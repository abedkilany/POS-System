import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<String?> _sqliteLocalValue(String key) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT value FROM local_key_values WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).get();
  return rows.isEmpty ? null : rows.single.data['value'] as String?;
}

Future<String?> _sqliteSettingValue(String key) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT value FROM settings WHERE key = ?',
    variables: <Variable<Object>>[Variable<String>(key)],
  ).get();
  return rows.isEmpty ? null : rows.single.data['value'] as String?;
}

Future<int> _rowCount(String table) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS count FROM $table',
  ).get();
  return rows.single.data['count'] as int;
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R17-A03-W3-SET-001-FA-01 transport write abort restores identity preimages',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      final identityBefore = store.runtime.identity;
      final durableIdentityBefore =
          LocalDatabaseService.getString('app_identity_v1');
      final rawIdentityBefore = await _sqliteLocalValue('app_identity_v1');
      final stateBefore = SyncDeviceStateStore.load(identityBefore);
      final durableTransportBefore = LocalDatabaseService.getString(
        'host_authoritative_sync_device_state_v1',
      );
      final rawTransportBefore =
          await _sqliteSettingValue('host_authoritative_sync_device_state_v1');
      final activeUserBefore = store.security.activeUser;
      final activeRoleBefore = store.security.currentRole;
      final rememberLoginBefore = store.security.rememberLogin;
      final usersBefore = await BusinessSqliteStore.readUsers(database);
      final rolesBefore = await BusinessSqliteStore.readRoles(database);
      final queueBefore = await SyncSqliteStore.readSyncQueueJson(database);
      final changesBefore = await SyncSqliteStore.readSyncChangesJson(database);
      final syncEventsBefore = await _rowCount('sync_events');
      final pendingChangesBefore = await _rowCount('pending_sync_changes');
      var notificationCount = 0;
      void listener() => notificationCount++;
      store.addListener(listener);
      addTearDown(() => store.removeListener(listener));

      await database.customStatement('''
        CREATE TEMP TRIGGER r17_a03_w3_reject_setup_transport_write
        BEFORE INSERT ON settings
        WHEN NEW.key = 'host_authoritative_sync_device_state_v1'
        BEGIN
          SELECT RAISE(ABORT, 'injected R17 A03 W3 setup transport failure');
        END
      ''');
      try {
        await expectLater(
          store.runtime.updateIdentityDuringSetup(
            identityBefore.copyWith(
              storeId: 'ST-R17-A03-W3-SET001',
              branchId: 'BR-R17-A03-W3-SET001',
            ),
          ),
          throwsA(
            predicate<Object>(
              (error) => error
                  .toString()
                  .contains('injected R17 A03 W3 setup transport failure'),
            ),
          ),
        );
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS r17_a03_w3_reject_setup_transport_write',
        );
      }

      expect(store.runtime.identity.toJson(), identityBefore.toJson());
      expect(
        LocalDatabaseService.getString('app_identity_v1'),
        durableIdentityBefore,
      );
      expect(await _sqliteLocalValue('app_identity_v1'), rawIdentityBefore);
      expect(
        SyncDeviceStateStore.load(identityBefore).toJson(),
        stateBefore.toJson(),
      );
      expect(
        LocalDatabaseService.getString(
          'host_authoritative_sync_device_state_v1',
        ),
        durableTransportBefore,
      );
      expect(
        await _sqliteSettingValue('host_authoritative_sync_device_state_v1'),
        rawTransportBefore,
      );
      expect(store.security.activeUser?.id, activeUserBefore?.id);
      expect(store.security.currentRole, activeRoleBefore);
      expect(store.security.rememberLogin, rememberLoginBefore);
      expect(
        (await BusinessSqliteStore.readUsers(database))
            .map((user) => user.toJson())
            .toList(),
        usersBefore.map((user) => user.toJson()).toList(),
      );
      expect(
        (await BusinessSqliteStore.readRoles(database))
            .map((role) => role.toJson())
            .toList(),
        rolesBefore.map((role) => role.toJson()).toList(),
      );
      expect(await SyncSqliteStore.readSyncQueueJson(database), queueBefore);
      expect(await SyncSqliteStore.readSyncChangesJson(database), changesBefore);
      expect(await _rowCount('sync_events'), syncEventsBefore);
      expect(await _rowCount('pending_sync_changes'), pendingChangesBefore);
      expect(notificationCount, 0);

      await store.runtime.updateIdentityDuringSetup(
        identityBefore.copyWith(
          storeId: 'ST-R17-A03-W3-SET001',
          branchId: 'BR-R17-A03-W3-SET001',
        ),
      );
      expect(store.runtime.identity.storeId, 'ST-R17-A03-W3-SET001');
      expect(store.runtime.identity.branchId, 'BR-R17-A03-W3-SET001');
      expect(notificationCount, 1);
    },
  );
}
