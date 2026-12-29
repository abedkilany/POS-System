import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/storage/sqlite/sync_sqlite_store.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'helpers/dart_library_source.dart';
import 'phase5_manufacturing_transfer_test.dart' as support;

String _library(String path) => readDartLibrarySource(path);

String _method(String source, String declarationPrefix) =>
    extractDartMethodSource(source, declarationPrefix);

Future<String?> _sqliteLocalValue(String key) async {
  final rows = await SqliteMigrationManager.database!.customSelect(
    'SELECT value FROM local_key_values WHERE key = ?',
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
    'AUD-T01C-R17-A03-W3-SEC-012-FA-02 remote password cache is reconciled before local owner write',
    () {
      final source = _library(
        'lib/features/account/store_account_dashboard_page.dart',
      );
      final changePassword = _method(source, 'Future<void> _changePassword()');
      final cacheResult = changePassword.indexOf(
        'await AccountAuthService.cacheOnlineResult(',
      );
      final localOwnerWrite = changePassword.indexOf(
        'await widget.store.security.applyStoreOwnerCredentials(',
      );

      expect(cacheResult, greaterThanOrEqualTo(0));
      expect(localOwnerWrite, greaterThan(cacheResult));
      expect(
        changePassword,
        contains('direct_password_changed_local_owner_not_updated'),
      );
    },
  );

  test(
    'AUD-T01C-R17-A03-W3-SEC-012-FA-01 owner credential write abort restores local preimages',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      addTearDown(support.shutdownPhase5SqliteStoreForTesting);

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.storeOwnerCredentials,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      final ownerBefore = store.security.storeOwnerUser!;
      final activeUserBefore = store.security.activeUser!;
      final durableUsersBefore = await BusinessSqliteStore.readUsers(database);
      final durableRolesBefore = await BusinessSqliteStore.readRoles(database);
      final rawUsersBefore = await _sqliteLocalValue('users_v1');
      final rawRolesBefore = await _sqliteLocalValue('roles_v1');
      final queueBefore = await SyncSqliteStore.readSyncQueueJson(database);
      final changesBefore = await SyncSqliteStore.readSyncChangesJson(database);
      final syncEventsBefore = await _rowCount('sync_events');
      final pendingChangesBefore = await _rowCount('pending_sync_changes');
      final auditRowsBefore = await _rowCount('audit_logs');
      var notificationCount = 0;
      void listener() => notificationCount++;
      store.addListener(listener);
      addTearDown(() => store.removeListener(listener));

      await database.customStatement('''
        CREATE TEMP TRIGGER r17_a03_w3_reject_owner_user_write
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = 'users_v1'
        BEGIN
          SELECT RAISE(ABORT, 'injected R17 A03 W3 owner credential persistence failure');
        END
      ''');
      try {
        await expectLater(
          store.security.applyStoreOwnerCredentials(
            username: ownerBefore.username,
            password: 'NewOwnerPass123',
          ),
          throwsA(
            predicate<Object>(
              (error) => error.toString().contains(
                'injected R17 A03 W3 owner credential persistence failure',
              ),
            ),
          ),
        );

        expect(store.security.storeOwnerUser?.toJson(), ownerBefore.toJson());
        expect(store.security.activeUser?.toJson(), activeUserBefore.toJson());
        expect(
          (await BusinessSqliteStore.readUsers(database))
              .map((user) => user.toJson())
              .toList(),
          durableUsersBefore.map((user) => user.toJson()).toList(),
        );
        expect(
          (await BusinessSqliteStore.readRoles(database))
              .map((role) => role.toJson())
              .toList(),
          durableRolesBefore.map((role) => role.toJson()).toList(),
        );
        expect(await _sqliteLocalValue('users_v1'), rawUsersBefore);
        expect(await _sqliteLocalValue('roles_v1'), rawRolesBefore);
        expect(await SyncSqliteStore.readSyncQueueJson(database), queueBefore);
        expect(await SyncSqliteStore.readSyncChangesJson(database), changesBefore);
        expect(await _rowCount('sync_events'), syncEventsBefore);
        expect(await _rowCount('pending_sync_changes'), pendingChangesBefore);
        expect(await _rowCount('audit_logs'), auditRowsBefore);
        expect(notificationCount, 0);
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS r17_a03_w3_reject_owner_user_write',
        );
      }

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.storeOwnerCredentials,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.applyStoreOwnerCredentials(
        username: ownerBefore.username,
        password: 'NewOwnerPass123',
      );
      final ownerAfter = store.security.storeOwnerUser!;
      expect(ownerAfter.passwordHash, isNot(ownerBefore.passwordHash));
      expect(
        (await BusinessSqliteStore.readUsers(database))
            .singleWhere((user) => user.id == ownerBefore.id)
            .passwordHash,
        ownerAfter.passwordHash,
      );
      expect(notificationCount, 1);
    },
  );
}
