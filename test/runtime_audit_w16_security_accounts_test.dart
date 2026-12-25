import 'dart:async';
import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:drift/drift.dart' hide isNotNull;
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/store_bootstrap_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/main.dart' as ventio_entry;
import 'package:ventio/features/account/store_account_dashboard_page.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/app_identity.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<bool> _authorize(AppStore store, String action) =>
    store.security.authorizeSensitiveAction(
      action: action,
      password: 'OwnerPass123',
    );

Future<void> _reopenValidatedSqlite() async {
  final status = await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
  expect(status.sqliteFoundationReady, isTrue);
  await LocalDatabaseService.useSqliteDatabaseForTesting(
    SqliteMigrationManager.database!,
  );
  await LocalDatabaseService.initialize();
}

void main() {
  group('W16 account behavior', () {
    late AppStore store;

    setUp(() async {
      store = await support.readyPhase5SqliteStore();
    });

    tearDown(support.shutdownPhase5SqliteStoreForTesting);

    test('AUD-T01C-W16-SEC-001 repeat bootstrap is rejected without writes', () async {
      // AUD-T01C-W16-SEC-001-INVALID: reject a repeated setup attempt.
      // AUD-T01C-W16-SEC-001-PHYSICAL: durable user rows remain unchanged.
      // AUD-T01C-W16-SEC-001-ATOMIC: invalid repeated setup cannot alter identity.
      final identityBefore = store.runtime.identity;
      final usersBefore = (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
          .map((item) => jsonEncode(item.toJson()))
          .toList();
      await expectLater(
        StoreBootstrapService.completeInitialAdminSetup(
          store,
          fullName: 'Second Admin',
          username: 'second_admin',
          password: 'SecondAdminPass123',
        ),
        throwsStateError,
      );
      expect(store.runtime.identity, identityBefore);
      expect(
        (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
            .map((item) => jsonEncode(item.toJson()))
            .toList(),
        usersBefore,
      );

    });

    test('AUD-T01C-W16-SEC-001 first bootstrap persists after SQLite reopen', () async {
      // AUD-T01C-W16-SEC-001-RESTART: successful initial setup survives a fresh store.
      await LocalDatabaseService.setString(BusinessSqliteStore.usersKey, '[]');
      await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.usersKey);
      expect(store.security.users, isEmpty);

      await StoreBootstrapService.completeInitialAdminSetup(
        store,
        fullName: 'First Bootstrap Owner',
        username: 'first_bootstrap_owner',
        password: 'FirstBootstrapPass123',
      );
      final created = store.security.users.single;
      final identityAfterSetup = store.runtime.identity;
      expect(created.username, 'first_bootstrap_owner');
      expect(identityAfterSetup.deviceRole, DeviceRole.host);
      expect(
        (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
            .singleWhere((item) => item.id == created.id)
            .passwordHash,
        isNot('FirstBootstrapPass123'),
      );

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final restarted = AppStore();
      try {
        await restarted.runtime.initialize();
        expect(
          restarted.runtime.identity.toJson(),
          identityAfterSetup.toJson(),
        );
        final persisted = restarted.security.users.single;
        expect(persisted.id, created.id);
        expect(persisted.username, 'first_bootstrap_owner');
        expect(persisted.fullName, 'First Bootstrap Owner');
        expect(await restarted.security.login('FIRST_BOOTSTRAP_OWNER', 'FirstBootstrapPass123'), isTrue);
      } finally {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      }
    });

    test('AUD-T01C-W16-SEC-001-CANDIDATE user-row abort exposes split bootstrap state', () async {
      // Candidate: independently observe identity, transport, user rows, and session after a durable user-write abort.
      await LocalDatabaseService.setString(BusinessSqliteStore.usersKey, '[]');
      await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.usersKey);
      await store.security.logout();
      expect(store.security.users, isEmpty);
      expect(store.security.activeUser, isNull);

      final database = SqliteMigrationManager.database!;
      final rolesBefore = (await BusinessSqliteStore.readRoles(database))
          .map((role) => jsonEncode(role.toJson()))
          .toList();
      await database.customStatement('''
        CREATE TRIGGER w16_reject_initial_admin_insert
        BEFORE INSERT ON app_users
        WHEN NEW.username = 'sec001_atomic_owner'
        BEGIN
          SELECT RAISE(ABORT, 'injected W16 initial admin persistence failure');
        END
      ''');
      try {
        await expectLater(
          StoreBootstrapService.completeInitialAdminSetup(
            store,
            fullName: 'Atomic Bootstrap Owner',
            username: 'sec001_atomic_owner',
            password: 'AtomicBootstrapPass123',
          ),
          throwsA(anything),
        );

        final persistedIdentity = jsonDecode(
          LocalDatabaseService.getString('app_identity_v1')!,
        ) as Map<String, dynamic>;
        expect(store.runtime.identity.deviceRole, DeviceRole.host);
        expect(persistedIdentity['deviceRole'], DeviceRole.host.name);
        final persistedTransport =
            SyncDeviceStateStore.load(store.runtime.identity).activeTransport;
        expect(persistedTransport, store.runtime.identity.activeSyncTransport);

        expect(await BusinessSqliteStore.readUsers(database), isEmpty);
        expect(
          (await BusinessSqliteStore.readRoles(database))
              .map((role) => jsonEncode(role.toJson()))
              .toList(),
          rolesBefore,
        );
        expect(store.security.users, isEmpty);
        expect(store.security.activeUser, isNull);
        expect(LocalDatabaseService.getString('active_user_v1'), '');
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w16_reject_initial_admin_insert',
        );
      }
    });

    test('AUD-T01C-W16-SEC-002 invalid login boundaries preserve session', () async {
      // AUD-T01C-W16-SEC-002-INVALID: malformed credentials cannot switch sessions.
      final activeBefore = store.security.activeUser?.id;
      expect(await store.security.login('missing_user', 'bad-password'), isFalse);
      expect(await store.security.login('owner', 'bad-password'), isFalse);
      expect(store.security.activeUser?.id, activeBefore);
    });

    test('AUD-T01C-W16-SEC-002 remembered login persists normalized credentials', () async {
      // AUD-T01C-W16-SEC-002-CROSS: account authentication updates session/user state.
      // AUD-T01C-W16-SEC-002-PHYSICAL: the SQLite row is read after login.
      // AUD-T01C-W16-SEC-002-RESTART: fresh AppStore restores remembered user.
      await store.security.logout();
      expect(await store.security.login(' OWNER ', 'OwnerPass123', remember: true), isTrue);
      expect(store.security.activeUser?.username, 'owner');
      final rememberedUserId = store.security.activeUser!.id;
      final row = (await BusinessSqliteStore.readUsers(
        SqliteMigrationManager.database!,
      )).singleWhere((user) => user.id == store.security.activeUser!.id);
      expect(row.lastLoginAt, isNotNull);
      expect(row.passwordHash, isNot('OwnerPass123'));

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final restarted = AppStore();
      try {
        await restarted.runtime.initialize();
        expect(restarted.security.activeUser?.id, rememberedUserId);
        expect(restarted.security.rememberLogin, isTrue);
        expect(LocalDatabaseService.getString('active_user_v1'), rememberedUserId);
        expect(LocalDatabaseService.getString('remember_login_v1'), 'true');
      } finally {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      }
    });

    test('AUD-T01C-W16-SEC-002 concurrent and repeated logins keep one account', () async {
      // AUD-T01C-W16-SEC-002-RETRY: repeated successful sign-in retains one user identity.
      // AUD-T01C-W16-SEC-002-CONCURRENCY: competing successful logins target one account.
      await store.security.logout();
      expect(await store.security.login('owner', 'OwnerPass123', remember: true), isTrue);
      expect(await store.security.login(' OWNER ', 'OwnerPass123', remember: true), isTrue);
      await store.security.logout();
      final outcomes = await Future.wait([
        store.security.login('owner', 'OwnerPass123', remember: true),
        store.security.login(' OWNER ', 'OwnerPass123', remember: true),
      ]);
      expect(outcomes, everyElement(isTrue));
      expect(store.security.users.where((item) => item.username == 'owner'), hasLength(1));
      expect((await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!)).where((item) => item.username == 'owner'), hasLength(1));
    });

    test('AUD-T01C-W16-SEC-002 failed durable login save does not leave a session', () async {
      // AUD-T01C-W16-SEC-002-FAILURE: SQLite user-write abort must fail closed.
      await store.security.logout();
      final owner = store.security.storeOwnerUser!;
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w16_reject_login_write
        BEFORE INSERT ON app_users
        WHEN NEW.id = '${owner.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected W16 login persistence failure');
        END
      ''');
      try {
        await expectLater(
          store.security.login('owner', 'OwnerPass123', remember: true),
          throwsA(anything),
        );
        expect(store.security.activeUser, isNull);
        expect((await BusinessSqliteStore.readUsers(database)).singleWhere((item) => item.id == owner.id).lastLoginAt, owner.lastLoginAt);
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS w16_reject_login_write');
      }
    });

    test('AUD-T01C-W16-SEC-003 logout clears active session', () async {
      // AUD-T01C-W16-SEC-003-CROSS: local auth and security account remain consistent.
      // AUD-T01C-W16-SEC-003-RETRY: a repeated logout is harmless before new login.
      expect(store.security.activeUser, isNotNull);
      await store.security.logout();
      await store.security.logout();
      expect(store.security.activeUser, isNull);
      expect(await store.security.login('owner', 'OwnerPass123'), isTrue);
    });

    test('AUD-T01C-W16-SEC-004 invalid and duplicate user writes are rejected atomically', () async {
      // AUD-T01C-W16-SEC-004-INVALID: invalid/duplicate request makes no account rows.
      // AUD-T01C-W16-SEC-004-ATOMIC: both memory and SQLite remain unchanged.
      final before = store.security.users.length;
      await _authorize(store, SensitiveAction.usersManage);
      await expectLater(
        store.security.addOrUpdateUser(
          const AppUser(id: 'w16-invalid', fullName: ' ', username: 'blank', passwordHash: '', roleId: 'admin'),
          password: 'ValidPass123',
        ),
        throwsArgumentError,
      );
      await expectLater(
        store.security.addOrUpdateUser(
          const AppUser(id: 'w16-duplicate', fullName: 'Duplicate', username: ' OWNER ', passwordHash: '', roleId: 'admin'),
          password: 'ValidPass123',
        ),
        throwsArgumentError,
      );
      expect(store.security.users, hasLength(before));
      expect((await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!)), hasLength(before));
    });

    test('AUD-T01C-W16-SEC-004 repeat user upsert has one durable identity', () async {
      // AUD-T01C-W16-SEC-004-RETRY: replay is keyed to the same stable user ID.
      await _authorize(store, SensitiveAction.usersManage);
      const user = AppUser(
        id: 'w16-idempotent-user',
        fullName: 'W16 Staff',
        username: 'w16_staff',
        passwordHash: '',
        roleId: 'admin',
      );
      await store.security.addOrUpdateUser(user, password: 'StaffPass123');
      await store.security.addOrUpdateUser(user.copyWith(fullName: 'W16 Staff'), password: 'StaffPass123');
      expect(store.security.users.where((item) => item.id == user.id), hasLength(1));
      final persisted = (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
          .where((item) => item.id == user.id);
      expect(persisted, hasLength(1));
      expect(persisted.single.username, 'w16_staff');
    });

    test('AUD-T01C-W16-SEC-004 concurrent duplicate usernames produce one account', () async {
      // AUD-T01C-W16-SEC-004-CONCURRENCY: competing creates must preserve the unique-name invariant.
      await _authorize(store, SensitiveAction.usersManage);
      Future<bool> create(String id) async {
        try {
          await store.security.addOrUpdateUser(
            AppUser(
              id: id,
              fullName: id,
              username: 'w16_concurrent_name',
              passwordHash: '',
              roleId: 'admin',
            ),
            password: 'ConcurrentPass123',
          );
          return true;
        } on ArgumentError {
          return false;
        }
      }

      final outcomes = await Future.wait([
        create('w16-concurrent-a'),
        create('w16-concurrent-b'),
      ]);
      expect(outcomes.where((created) => created), hasLength(1));
      expect(
        store.security.users.where((item) => item.username == 'w16_concurrent_name'),
        hasLength(1),
      );
    });

    test('AUD-T01C-W16-SEC-004 failed durable create leaves no in-memory user', () async {
      // AUD-T01C-W16-SEC-004-FAILURE: inject a physical SQLite write failure.
      await _authorize(store, SensitiveAction.usersManage);
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w16_reject_user_insert
        BEFORE INSERT ON app_users
        WHEN NEW.id = 'w16-fail-user'
        BEGIN
          SELECT RAISE(ABORT, 'injected W16 user persistence failure');
        END
      ''');
      try {
        await expectLater(
          store.security.addOrUpdateUser(
            const AppUser(
              id: 'w16-fail-user',
              fullName: 'Failure Case',
              username: 'w16_failure_case',
              passwordHash: '',
              roleId: 'admin',
            ),
            password: 'FailurePass123',
          ),
          throwsA(anything),
        );
        expect(store.security.users.any((item) => item.id == 'w16-fail-user'), isFalse);
        expect((await BusinessSqliteStore.readUsers(database)).any((item) => item.id == 'w16-fail-user'), isFalse);
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS w16_reject_user_insert');
      }
    });

    test('AUD-T01C-W16-SEC-005 edited user fields are persisted', () async {
      // AUD-T01C-W16-SEC-005-CROSS: security domain and SQLite record converge.
      // AUD-T01C-W16-SEC-005-PHYSICAL: verify through the durable SQLite store.
      // AUD-T01C-W16-SEC-005-SYNC: user edit creates a durable pending event.
      await _authorize(store, SensitiveAction.usersManage);
      const user = AppUser(id: 'w16-edit-user', fullName: 'Before', username: 'w16_before', passwordHash: '', roleId: 'admin');
      await store.security.addOrUpdateUser(user, password: 'StaffPass123');
      await store.security.addOrUpdateUser(user.copyWith(fullName: 'After', username: ' W16_AFTER '));
      final persisted = (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
          .singleWhere((item) => item.id == user.id);
      expect(persisted.fullName, 'After');
      expect(persisted.username, 'w16_after');
      final events = await SqliteMigrationManager.database!.customSelect(
        'SELECT operation, payload_json FROM pending_sync_changes WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          Variable<String>('user'),
          Variable<String>(user.id),
        ],
      ).get();
      expect(events.map((row) => row.data['operation']), contains('update'));
      final updatePayload = events
          .where((row) => row.data['operation'] == 'update')
          .map((row) => jsonDecode(row.data['payload_json'] as String) as Map)
          .single;
      expect(updatePayload['fullName'], 'After');
      expect(updatePayload['username'], 'w16_after');
    });

    test('AUD-T01C-W16-SEC-005 concurrent edits leave one matching account', () async {
      // AUD-T01C-W16-SEC-005-CONCURRENCY: competing edits must keep one ID and DB/cache agreement.
      await _authorize(store, SensitiveAction.usersManage);
      const user = AppUser(id: 'w16-concurrent-edit', fullName: 'Initial', username: 'w16_concurrent_edit', passwordHash: '', roleId: 'admin');
      await store.security.addOrUpdateUser(user, password: 'StaffPass123');
      await Future.wait([
        store.security.addOrUpdateUser(user.copyWith(fullName: 'Concurrent A')),
        store.security.addOrUpdateUser(user.copyWith(fullName: 'Concurrent B')),
      ]);
      final cached = store.security.users.where((item) => item.id == user.id).single;
      final persisted = (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
          .where((item) => item.id == user.id).single;
      expect(cached.fullName, anyOf('Concurrent A', 'Concurrent B'));
      expect(persisted.fullName, cached.fullName);
    });

    test('AUD-T01C-W16-SEC-005 failed durable edit preserves prior cache and row', () async {
      // AUD-T01C-W16-SEC-005-FAILURE: inject a SQLite user-row write abort.
      await _authorize(store, SensitiveAction.usersManage);
      const user = AppUser(id: 'w16-failed-edit', fullName: 'Before', username: 'w16_failed_edit', passwordHash: '', roleId: 'admin');
      await store.security.addOrUpdateUser(user, password: 'StaffPass123');
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w16_reject_user_edit
        BEFORE INSERT ON app_users
        WHEN NEW.id = 'w16-failed-edit'
        BEGIN
          SELECT RAISE(ABORT, 'injected W16 user edit failure');
        END
      ''');
      try {
        await expectLater(
          store.security.addOrUpdateUser(user.copyWith(fullName: 'After')),
          throwsA(anything),
        );
        expect(store.security.users.singleWhere((item) => item.id == user.id).fullName, 'Before');
        expect((await BusinessSqliteStore.readUsers(database)).singleWhere((item) => item.id == user.id).fullName, 'Before');
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS w16_reject_user_edit');
      }
    });

    test('AUD-T01C-W16-SEC-006 deleting a user removes the database row', () async {
      // AUD-T01C-W16-SEC-006-PHYSICAL: the target row is removed from SQLite.
      // AUD-T01C-W16-SEC-006-CROSS: cached and durable account state agree.
      // AUD-T01C-W16-SEC-006-SYNC: deletion writes a matching durable event.
      await _authorize(store, SensitiveAction.usersManage);
      const user = AppUser(id: 'w16-delete-user', fullName: 'Delete Me', username: 'w16_delete', passwordHash: '', roleId: 'admin');
      await store.security.addOrUpdateUser(user, password: 'StaffPass123');
      await _authorize(store, SensitiveAction.usersManage);
      await store.security.deleteUser(user.id);
      expect(store.security.users.any((item) => item.id == user.id), isFalse);
      expect((await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!)).any((item) => item.id == user.id), isFalse);
      final events = await SqliteMigrationManager.database!.customSelect(
        'SELECT operation, payload_json FROM pending_sync_changes WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          Variable<String>('user'),
          Variable<String>(user.id),
        ],
      ).get();
      expect(events.map((row) => row.data['operation']), contains('delete'));
      final deletePayload = events
          .where((row) => row.data['operation'] == 'delete')
          .map((row) => jsonDecode(row.data['payload_json'] as String) as Map)
          .single;
      expect(deletePayload['username'], 'w16_delete');
    });

    test('AUD-T01C-W16-SEC-006 invalid deletion targets leave administrator intact', () async {
      // AUD-T01C-W16-SEC-006-INVALID: missing and protected IDs are rejected.
      await _authorize(store, SensitiveAction.usersManage);
      await expectLater(store.security.deleteUser('w16-missing-user'), throwsStateError);
      await _authorize(store, SensitiveAction.usersManage);
      await expectLater(store.security.deleteUser(store.security.storeOwnerUser!.id), throwsStateError);
      expect(store.security.storeOwnerUser, isNotNull);
      expect(
        (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
            .any((item) => item.isSystem && item.roleId == 'admin'),
        isTrue,
      );
    });

    test('AUD-T01C-W16-SEC-007 and SEC-008 role permissions are normalized on create and edit', () async {
      // AUD-T01C-W16-SEC-007-PHYSICAL: created role fields are read from SQLite.
      // AUD-T01C-W16-SEC-007-SYNC: role changes create durable pending events.
      // AUD-T01C-W16-SEC-008-SYNC: repeated role edit writes the latest payload.
      await _authorize(store, SensitiveAction.rolesManage);
      const role = UserRole(id: 'w16-role', name: '  Clerk ', permissions: {AppPermission.salesView, 'not.a.permission'});
      await store.security.addOrUpdateRole(role);
      expect(store.security.roleById(role.id)!.name, 'Clerk');
      expect(store.security.roleById(role.id)!.permissions, {AppPermission.salesView});
      await _authorize(store, SensitiveAction.rolesManage);
      await store.security.addOrUpdateRole(role.copyWith(name: 'Senior Clerk', permissions: {AppPermission.salesView, AppPermission.salesCreate}));
      await store.security.addOrUpdateRole(role.copyWith(name: 'Senior Clerk', permissions: {AppPermission.salesView, AppPermission.salesCreate}));
      final persisted = (await BusinessSqliteStore.readRoles(SqliteMigrationManager.database!)).singleWhere((item) => item.id == role.id);
      expect(persisted.name, 'Senior Clerk');
      expect(persisted.permissions, {AppPermission.salesView, AppPermission.salesCreate});
      expect(store.security.roles.where((item) => item.id == role.id), hasLength(1));
      final events = await SqliteMigrationManager.database!.customSelect(
        'SELECT operation, payload_json FROM pending_sync_changes WHERE entity_type = ? AND entity_id = ?',
        variables: <Variable<Object>>[
          Variable<String>('role'),
          Variable<String>(role.id),
        ],
      ).get();
      expect(events.map((row) => row.data['operation']), contains('update'));
      final updatePayloads = events
          .where((row) => row.data['operation'] == 'update')
          .map((row) => jsonDecode(row.data['payload_json'] as String) as Map)
          .toList();
      expect(updatePayloads, isNotEmpty);
      for (final updatePayload in updatePayloads) {
        expect(updatePayload['name'], 'Senior Clerk');
        expect(updatePayload['permissions'], contains(AppPermission.salesCreate));
      }
    });

    test('AUD-T01C-W16-SEC-008 failed durable role edit preserves prior role state', () async {
      // AUD-T01C-W16-SEC-008-FAILURE: inject a SQLite user_roles write abort.
      await _authorize(store, SensitiveAction.rolesManage);
      const role = UserRole(id: 'w16-failed-role-edit', name: 'Before', permissions: {AppPermission.salesView});
      await store.security.addOrUpdateRole(role);
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w16_reject_role_edit
        BEFORE INSERT ON user_roles
        WHEN NEW.id = 'w16-failed-role-edit'
        BEGIN
          SELECT RAISE(ABORT, 'injected W16 role edit failure');
        END
      ''');
      try {
        await expectLater(
          store.security.addOrUpdateRole(role.copyWith(name: 'After', permissions: {AppPermission.salesCreate})),
          throwsA(anything),
        );
        expect(store.security.roleById(role.id)!.name, 'Before');
        expect((await BusinessSqliteStore.readRoles(database)).singleWhere((item) => item.id == role.id).name, 'Before');
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS w16_reject_role_edit');
      }
    });

    test('AUD-T01C-W16-SEC-007 concurrent same-ID role writes leave one matching role', () async {
      // AUD-T01C-W16-SEC-007-CONCURRENCY: concurrent create attempts preserve the role ID invariant.
      // AUD-T01C-W16-SEC-008-CONCURRENCY: concurrent updates leave cache and SQLite aligned.
      await _authorize(store, SensitiveAction.rolesManage);
      Future<void> writeRole(String name, String permission) =>
          store.security.addOrUpdateRole(UserRole(
            id: 'w16-concurrent-role',
            name: name,
            permissions: {permission},
          ));
      await Future.wait([
        writeRole('Concurrent Role A', AppPermission.salesView),
        writeRole('Concurrent Role B', AppPermission.salesCreate),
      ]);
      final cached = store.security.roles.where((item) => item.id == 'w16-concurrent-role').single;
      final persisted = (await BusinessSqliteStore.readRoles(SqliteMigrationManager.database!))
          .where((item) => item.id == 'w16-concurrent-role').single;
      expect(cached.name, anyOf('Concurrent Role A', 'Concurrent Role B'));
      expect(persisted.name, cached.name);
      expect(persisted.permissions, cached.permissions);
    });

    test('AUD-T01C-W16-SEC-007 failed durable role create leaves no role', () async {
      // AUD-T01C-W16-SEC-007-FAILURE: reject the physical role insert.
      await _authorize(store, SensitiveAction.rolesManage);
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w16_reject_role_create
        BEFORE INSERT ON user_roles
        WHEN NEW.id = 'w16-failed-role-create'
        BEGIN
          SELECT RAISE(ABORT, 'injected W16 role create failure');
        END
      ''');
      try {
        await expectLater(
          store.security.addOrUpdateRole(const UserRole(
            id: 'w16-failed-role-create',
            name: 'Failure Role',
            permissions: {AppPermission.salesView},
          )),
          throwsA(anything),
        );
        expect(store.security.roleById('w16-failed-role-create'), isNull);
        expect((await BusinessSqliteStore.readRoles(database)).any((item) => item.id == 'w16-failed-role-create'), isFalse);
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS w16_reject_role_create');
      }
    });

    test('AUD-T01C-W16-SEC-009 cannot delete an assigned role or built-in admin role', () async {
      // AUD-T01C-W16-SEC-009-INVALID: protected delete requests are rejected.
      // AUD-T01C-W16-SEC-009-PHYSICAL: rejected deletion leaves the durable row.
      // AUD-T01C-W16-SEC-009-CROSS: a role referenced by a user cannot be removed.
      await _authorize(store, SensitiveAction.rolesManage);
      await expectLater(store.security.deleteRole('admin'), throwsStateError);
      await store.security.addOrUpdateRole(const UserRole(id: 'w16-assigned-role', name: 'Assigned', permissions: {}));
      await _authorize(store, SensitiveAction.usersManage);
      await store.security.addOrUpdateUser(
        const AppUser(id: 'w16-assigned-user', fullName: 'Assigned', username: 'w16_assigned', passwordHash: '', roleId: 'w16-assigned-role'),
        password: 'StaffPass123',
      );
      await _authorize(store, SensitiveAction.rolesManage);
      await expectLater(store.security.deleteRole('w16-assigned-role'), throwsStateError);
      expect(store.security.roleById('w16-assigned-role'), isNotNull);
      expect(
        (await BusinessSqliteStore.readRoles(SqliteMigrationManager.database!))
            .any((item) => item.id == 'w16-assigned-role'),
        isTrue,
      );
    });

    test('AUD-T01C-M02-W2-SEC-006-FA-01 failed user delete leaves cache ahead of SQLite', () async {
      await _authorize(store, SensitiveAction.usersManage);
      const user = AppUser(
        id: 'w2-failed-delete-user',
        fullName: 'Failure Candidate User',
        username: 'w2_failed_delete_user',
        passwordHash: '',
        roleId: 'admin',
      );
      await store.security.addOrUpdateUser(user, password: 'StaffPass123');
      await _authorize(store, SensitiveAction.usersManage);
      final database = SqliteMigrationManager.database!;
      final pendingUserIntentsBefore = store.sync.pendingChanges
          .where((change) =>
              change.entityType == 'user' && change.entityId == user.id)
          .length;
      final deleteEventCountBefore = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(user.id)],
      ).getSingle();
      await database.customStatement('''
        CREATE TRIGGER w2_reject_user_soft_delete
        BEFORE UPDATE OF deleted_at ON app_users
        WHEN OLD.id = 'w2-failed-delete-user'
          AND NEW.deleted_at <> OLD.deleted_at
        BEGIN
          SELECT RAISE(ABORT, 'injected W2 user delete failure');
        END
      ''');
      try {
        await expectLater(
          store.security.deleteUser(user.id),
          throwsA(anything),
        );
        expect(store.security.users.any((item) => item.id == user.id), isFalse);
        final stagedUserDeletes = store.sync.pendingChanges
            .where((change) =>
                change.entityType == 'user' &&
                change.entityId == user.id &&
                change.operation == 'delete')
            .toList(growable: false);
        expect(stagedUserDeletes, hasLength(1));
        expect(
          store.sync.pendingChanges
              .where((change) =>
                  change.entityType == 'user' && change.entityId == user.id)
              .length,
          pendingUserIntentsBefore + 1,
        );
        final persisted = (await BusinessSqliteStore.readUsers(database))
            .singleWhere((item) => item.id == user.id);
        expect(persisted.isActive, isTrue);
        final rawUserPostimage = await database.customSelect(
          'SELECT COUNT(*) AS n FROM app_users '
          'WHERE id = ? AND deleted_at IS NULL',
          variables: <Variable<Object>>[Variable<String>(user.id)],
        ).getSingle();
        expect(rawUserPostimage.read<int>('n'), 1);
        final deleteEventCountAfter = await database.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events "
          "WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'",
          variables: <Variable<Object>>[Variable<String>(user.id)],
        ).getSingle();
        expect(
          deleteEventCountAfter.read<int>('n'),
          deleteEventCountBefore.read<int>('n'),
        );
        final durableDelete = await database.customSelect(
          "SELECT COUNT(*) AS n FROM pending_sync_changes "
          "WHERE entity_type = 'user' AND entity_id = ? AND operation = 'delete'",
          variables: <Variable<Object>>[Variable<String>(user.id)],
        ).getSingle();
        expect(durableDelete.read<int>('n'), 0);
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_user_soft_delete',
        );
      }
      await store.runtime.reloadAllAfterDatabaseChange();
      expect(
        store.security.users.singleWhere((item) => item.id == user.id).isActive,
        isTrue,
      );
      expect(
        store.sync.pendingChanges.where(
          (change) =>
              change.entityType == 'user' &&
              change.entityId == user.id &&
              change.operation == 'delete',
        ),
        isEmpty,
      );
    });

    test('AUD-T01C-M02-W2-SEC-009-FA-01 failed role delete leaves cache ahead of SQLite', () async {
      await _authorize(store, SensitiveAction.rolesManage);
      const role = UserRole(
        id: 'w2-failed-delete-role',
        name: 'Failure Candidate Role',
        permissions: {AppPermission.salesView},
      );
      await store.security.addOrUpdateRole(role);
      await _authorize(store, SensitiveAction.rolesManage);
      final database = SqliteMigrationManager.database!;
      final deleteEventsBefore = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'",
        variables: <Variable<Object>>[Variable<String>(role.id)],
      ).getSingle();
      await database.customStatement('''
        CREATE TRIGGER w2_reject_role_soft_delete
        BEFORE UPDATE OF deleted_at ON user_roles
        WHEN OLD.id = 'w2-failed-delete-role'
          AND NEW.deleted_at <> OLD.deleted_at
        BEGIN
          SELECT RAISE(ABORT, 'injected W2 role delete failure');
        END
      ''');
      try {
        await expectLater(
          store.security.deleteRole(role.id),
          throwsA(anything),
        );
        expect(store.security.roleById(role.id), isNull);
        final persisted = (await BusinessSqliteStore.readRoles(database))
            .singleWhere((item) => item.id == role.id);
        expect(persisted.id, role.id);
        expect(persisted.isDeleted, isFalse);
        final stagedDeletes = store.sync.pendingChanges
            .where((change) =>
                change.entityType == 'role' &&
                change.entityId == role.id &&
                change.operation == 'delete')
            .toList(growable: false);
        expect(stagedDeletes, hasLength(1));
        final durableDelete = await database.customSelect(
          "SELECT COUNT(*) AS n FROM pending_sync_changes "
          "WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'",
          variables: <Variable<Object>>[Variable<String>(role.id)],
        ).getSingle();
        expect(durableDelete.read<int>('n'), 0);
        final deleteEventsAfter = await database.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events "
          "WHERE entity_type = 'role' AND entity_id = ? AND operation = 'delete'",
          variables: <Variable<Object>>[Variable<String>(role.id)],
        ).getSingle();
        expect(
          deleteEventsAfter.read<int>('n'),
          deleteEventsBefore.read<int>('n'),
        );
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_role_soft_delete',
        );
      }
    });

    test('AUD-T01C-W16 security records rehydrate after a new AppStore initialize', () async {
      // AUD-T01C-W16-SEC-004-RESTART: newly created staff account rehydrates.
      // AUD-T01C-W16-SEC-005-RESTART: edited user fields rehydrate from SQLite.
      // AUD-T01C-W16-SEC-006-RESTART: deleted user stays absent after rehydration.
      // AUD-T01C-W16-SEC-007-RESTART: created role survives new AppStore initialization.
      // AUD-T01C-W16-SEC-008-RESTART: edited role values survive rehydration.
      // AUD-T01C-W16-SEC-009-RESTART: deleted unassigned role stays absent.
      await _authorize(store, SensitiveAction.rolesManage);
      await store.security.addOrUpdateRole(const UserRole(
        id: 'w16-restart-role',
        name: 'Before Restart',
        permissions: {AppPermission.salesView},
      ));
      await _authorize(store, SensitiveAction.usersManage);
      const keptUser = AppUser(
        id: 'w16-restart-kept-user',
        fullName: 'Before Restart',
        username: 'w16_restart_kept',
        passwordHash: '',
        roleId: 'w16-restart-role',
      );
      await store.security.addOrUpdateUser(keptUser, password: 'RestartPass123');
      await store.security.addOrUpdateUser(keptUser.copyWith(fullName: 'After Restart'));
      const deletedUser = AppUser(
        id: 'w16-restart-deleted-user',
        fullName: 'Delete Before Restart',
        username: 'w16_restart_deleted',
        passwordHash: '',
        roleId: 'admin',
      );
      await store.security.addOrUpdateUser(deletedUser, password: 'RestartPass123');
      await _authorize(store, SensitiveAction.usersManage);
      await store.security.deleteUser(deletedUser.id);
      await _authorize(store, SensitiveAction.rolesManage);
      await store.security.addOrUpdateRole(
        store.security.roleById('w16-restart-role')!
            .copyWith(name: 'After Restart', permissions: {AppPermission.salesCreate}),
      );
      await store.security.addOrUpdateRole(const UserRole(
        id: 'w16-restart-deleted-role',
        name: 'Delete Before Restart',
        permissions: {AppPermission.salesView},
      ));
      await _authorize(store, SensitiveAction.rolesManage);
      await store.security.deleteRole('w16-restart-deleted-role');

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final restarted = AppStore();
      try {
        await restarted.runtime.initialize();
        expect(restarted.security.users.singleWhere((item) => item.id == keptUser.id).fullName, 'After Restart');
        expect(restarted.security.users.any((item) => item.id == deletedUser.id), isFalse);
        expect(restarted.security.roleById('w16-restart-role')!.name, 'After Restart');
        expect(restarted.security.roleById('w16-restart-role')!.permissions, {AppPermission.salesCreate});
        expect(restarted.security.roleById('w16-restart-deleted-role'), isNull);
        final durableSyncIds = await SqliteMigrationManager.database!.customSelect(
          'SELECT entity_id, operation, payload_json FROM pending_sync_changes WHERE entity_id IN (?, ?, ?, ?) ORDER BY sequence',
          variables: <Variable<Object>>[
            Variable<String>(keptUser.id),
            Variable<String>(deletedUser.id),
            Variable<String>('w16-restart-role'),
            Variable<String>('w16-restart-deleted-role'),
          ],
        ).get();
        expect(durableSyncIds.map((row) => row.data['entity_id']), containsAll([
          keptUser.id,
          deletedUser.id,
          'w16-restart-role',
          'w16-restart-deleted-role',
        ]));
        final keptUserUpdate = durableSyncIds
            .where((row) => row.data['entity_id'] == keptUser.id && row.data['operation'] == 'update')
            .map((row) => jsonDecode(row.data['payload_json'] as String) as Map)
            .last;
        final deletedUserEvent = durableSyncIds
            .where((row) => row.data['entity_id'] == deletedUser.id && row.data['operation'] == 'delete')
            .map((row) => jsonDecode(row.data['payload_json'] as String) as Map)
            .single;
        final roleUpdate = durableSyncIds
            .where((row) => row.data['entity_id'] == 'w16-restart-role' && row.data['operation'] == 'update')
            .map((row) => jsonDecode(row.data['payload_json'] as String) as Map)
            .last;
        final deletedRoleEvent = durableSyncIds
            .where((row) => row.data['entity_id'] == 'w16-restart-deleted-role' && row.data['operation'] == 'delete')
            .map((row) => jsonDecode(row.data['payload_json'] as String) as Map)
            .single;
        expect(keptUserUpdate['fullName'], 'After Restart');
        expect(deletedUserEvent['username'], 'w16_restart_deleted');
        expect(roleUpdate['name'], 'After Restart');
        expect(deletedRoleEvent['name'], 'Delete Before Restart');
      } finally {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      }
    });

    test('AUD-T01C-W16-SEC-004 regular account cannot create users without permission', () async {
      await _authorize(store, SensitiveAction.rolesManage);
      await store.security.addOrUpdateRole(const UserRole(
        id: 'w16-restricted-role',
        name: 'Read Only',
        permissions: {AppPermission.salesView},
      ));
      await _authorize(store, SensitiveAction.usersManage);
      await store.security.addOrUpdateUser(
        const AppUser(
          id: 'w16-restricted-user',
          fullName: 'Read Only',
          username: 'w16_readonly',
          passwordHash: '',
          roleId: 'w16-restricted-role',
        ),
        password: 'ReadOnlyPass123',
      );
      await store.security.logout();
      expect(await store.security.login('w16_readonly', 'ReadOnlyPass123'), isTrue);
      await expectLater(
        store.security.addOrUpdateUser(
          const AppUser(
            id: 'w16-forbidden-user',
            fullName: 'Forbidden',
            username: 'w16_forbidden',
            passwordHash: '',
            roleId: 'w16-restricted-role',
          ),
          password: 'ForbiddenPass123',
        ),
        throwsStateError,
      );
      expect(store.security.users.any((item) => item.id == 'w16-forbidden-user'), isFalse);
    });

    test('AUD-T01C-W16-SEC-010 permission reset rejects invalid targets and accepts valid reset', () async {
      // AUD-T01C-W16-SEC-010-PERMISSIONS: reset requires the supported owner flow.
      // AUD-T01C-W16-SEC-010-PHYSICAL: the new credential works through login.
      expect(await store.security.applySupportPasswordResetToLocalUser(username: 'missing', newPassword: 'ValidPass123'), isFalse);
      expect(await store.security.applySupportPasswordResetToLocalUser(username: 'owner', newPassword: 'short'), isFalse);
      expect(await store.security.applySupportPasswordResetToLocalUser(username: ' OWNER ', newPassword: 'ResetPass123'), isTrue);
      expect(await store.security.login('owner', 'OwnerPass123'), isFalse);
      expect(await store.security.login(' OWNER ', 'ResetPass123'), isTrue);
    });

    test('AUD-T01C-W16-SEC-012 owner password change replaces local credential', () async {
      // AUD-T01C-W16-SEC-012-PERMISSIONS: sensitive owner-action authorization gates mutation.
      await _authorize(store, SensitiveAction.storeOwnerCredentials);
      await expectLater(
        store.security.applyStoreOwnerCredentials(username: 'new_owner', password: '12345'),
        throwsArgumentError,
      );
      await _authorize(store, SensitiveAction.storeOwnerCredentials);
      await store.security.applyStoreOwnerCredentials(username: ' new_owner ', password: 'NewOwnerPass123');
      expect(await store.security.login('owner', 'OwnerPass123'), isFalse);
      expect(await store.security.login(' NEW_OWNER ', 'NewOwnerPass123'), isTrue);
      expect(store.security.storeOwnerUser!.passwordHash, isNot('NewOwnerPass123'));
    });

    test('AUD-T01C-W16-SEC-011 recovery rejects malformed identity before local mutation', () async {
      final priorStoreId = store.runtime.identity.storeId;
      await expectLater(
        store.security.recoverOnlineStoreOwnerIdentity(
          storeId: 'bad', branchId: 'BR-RECOVERY1', storeName: 'Recovered',
          username: 'owner', password: 'RecoveryPass123', activateUser: false,
        ),
        throwsArgumentError,
      );
      expect(store.runtime.identity.storeId, priorStoreId);
    });

    test('AUD-T01C-W16-AUX-080 migration moves legacy tokens to secure storage once', () async {
      // AUD-T01C-W16-AUX-080-NORMAL: valid cache values migrate and remain readable.
      // AUD-T01C-W16-AUX-080-PHYSICAL: tokens are fetched from secure storage.
      // AUD-T01C-W16-AUX-080-RETRY: a second migration keeps the same token values.
      // AUD-T01C-W16-AUX-080-CONCURRENCY: simultaneous startup migrations preserve token values.
      final legacy = <String, Object?>{
        'mode': 'account',
        'accountId': 'w16-legacy-account',
        'storeId': 'ST-W16LEGACY',
        'branchId': 'BR-W16LEGACY',
        'subscriptionStatus': 'active',
        'accountType': 'store_owner',
        'adminToken': 'legacy-admin-token',
        'accountToken': 'legacy-account-token',
        'refreshToken': 'legacy-refresh-token',
      };
      await LocalDatabaseService.setString(AccountAuthCache.key, jsonEncode(legacy));
      await Future.wait([
        AccountAuthCache.migrateLegacySecrets(),
        AccountAuthCache.migrateLegacySecrets(),
      ]);
      await AccountAuthCache.migrateLegacySecrets();
      final safeJson = jsonDecode(LocalDatabaseService.getString(AccountAuthCache.key)!) as Map;
      expect(safeJson.containsKey('adminToken'), isFalse);
      expect(safeJson.containsKey('accountToken'), isFalse);
      expect(safeJson.containsKey('refreshToken'), isFalse);
      expect(LocalDatabaseService.getSecureString('account_auth_admin_token_v1'), 'legacy-admin-token');
      expect(LocalDatabaseService.getSecureString('account_auth_account_token_v1'), 'legacy-account-token');
      expect(LocalDatabaseService.getSecureString('account_auth_refresh_token_v1'), 'legacy-refresh-token');
      expect(AccountAuthCache.load()?.accountToken, 'legacy-account-token');
    });

    test('AUD-T01C-W16-AUX-080 invalid cache JSON is preserved without secret writes', () async {
      // AUD-T01C-W16-AUX-080-INVALID: malformed cache is preserved unchanged.
      // AUD-T01C-W16-AUX-080-ATOMIC: parse failure leaves legacy bytes intact.
      await LocalDatabaseService.setString(AccountAuthCache.key, '{malformed');
      await AccountAuthCache.migrateLegacySecrets();
      expect(LocalDatabaseService.getString(AccountAuthCache.key), '{malformed');
      expect(LocalDatabaseService.getSecureString('account_auth_admin_token_v1'), isNull);
      expect(LocalDatabaseService.getSecureString('account_auth_account_token_v1'), isNull);
      expect(LocalDatabaseService.getSecureString('account_auth_refresh_token_v1'), isNull);
    });

    test(
      'AUD-T01C-W16-AUX-080-FAILURE-CANDIDATE secure write failure leaves legacy JSON and partial secure values',
      () async {
        // Candidate only: a failing platform write can expose split state.
        // It does not assert rollback or an approved migration failure contract.
        const secureStorageChannel =
            MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
        const failingKey = 'account_auth_account_token_v1';
        final secureValues = <String, String>{};
        final writesSettled = Completer<void>();
        var writeCalls = 0;
        final messenger =
            TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
        messenger.setMockMethodCallHandler(secureStorageChannel, (call) async {
          final arguments = call.arguments as Map<Object?, Object?>? ??
              const <Object?, Object?>{};
          final key = arguments['key'] as String? ?? '';
          switch (call.method) {
            case 'read':
              return secureValues[key];
            case 'write':
              writeCalls += 1;
              if (writeCalls == 3 && !writesSettled.isCompleted) {
                writesSettled.complete();
              }
              if (key == failingKey) {
                throw PlatformException(code: 'injected_secure_write_failure');
              }
              secureValues[key] = arguments['value'] as String? ?? '';
              return null;
            case 'delete':
              secureValues.remove(key);
              return null;
            case 'containsKey':
              return secureValues.containsKey(key);
            case 'readAll':
              return secureValues;
            default:
              return null;
          }
        });
        addTearDown(
          () => messenger.setMockMethodCallHandler(secureStorageChannel, null),
        );

        final legacy = <String, Object?>{
          'mode': 'account',
          'accountId': 'w16-atomicity-account',
          'storeId': 'ST-W16ATOMIC',
          'branchId': 'BR-W16ATOMIC',
          'subscriptionStatus': 'active',
          'accountType': 'store_owner',
          'adminToken': 'atomic-admin-token',
          'accountToken': 'atomic-account-token',
          'refreshToken': 'atomic-refresh-token',
        };
        await LocalDatabaseService.setString(
          AccountAuthCache.key,
          jsonEncode(legacy),
        );

        await AccountAuthCache.migrateLegacySecrets();
        await writesSettled.future;

        final persisted = await SqliteMigrationManager.database!.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: <Variable<Object>>[
            Variable<String>(AccountAuthCache.key),
          ],
        ).getSingle();
        final persistedJson =
            jsonDecode(persisted.read<String>('value')) as Map<String, dynamic>;
        expect(persistedJson['adminToken'], 'atomic-admin-token');
        expect(persistedJson['accountToken'], 'atomic-account-token');
        expect(persistedJson['refreshToken'], 'atomic-refresh-token');
        expect(secureValues, isNotEmpty);
        expect(secureValues.containsKey(failingKey), isFalse);
      },
    );

    testWidgets('AUD-T01C-W16-AUX-080 main startup migrates legacy secrets after SQLite reopen', (tester) async {
      final legacy = <String, Object?>{
        'mode': 'account',
        'accountId': 'w16-main-restart-account',
        'storeId': 'ST-W16MAINRESTART',
        'branchId': 'BR-W16MAINRESTART',
        'subscriptionStatus': 'active',
        'accountType': 'store_owner',
        'adminToken': 'main-restart-admin-token',
        'accountToken': 'main-restart-account-token',
        'refreshToken': 'main-restart-refresh-token',
      };
      await LocalDatabaseService.setString(AccountAuthCache.key, jsonEncode(legacy));

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      await ventio_entry.main();
      await tester.pump();
      await tester.runAsync(() async {
        final deadline = DateTime.now().add(const Duration(seconds: 5));
        while (DateTime.now().isBefore(deadline)) {
          final safeJson = LocalDatabaseService.getString(AccountAuthCache.key);
          final adminToken =
              LocalDatabaseService.getSecureString('account_auth_admin_token_v1');
          final accountToken =
              LocalDatabaseService.getSecureString('account_auth_account_token_v1');
          final refreshToken =
              LocalDatabaseService.getSecureString('account_auth_refresh_token_v1');
          if (safeJson != null &&
              !safeJson.contains('main-restart-account-token') &&
              adminToken == 'main-restart-admin-token' &&
              accountToken == 'main-restart-account-token' &&
              refreshToken == 'main-restart-refresh-token') {
            return;
          }
          await Future<void>.delayed(const Duration(milliseconds: 10));
        }
      });

      final safeJson =
          jsonDecode(LocalDatabaseService.getString(AccountAuthCache.key)!) as Map;
      expect(safeJson.containsKey('adminToken'), isFalse);
      expect(safeJson.containsKey('accountToken'), isFalse);
      expect(safeJson.containsKey('refreshToken'), isFalse);
      expect(
        LocalDatabaseService.getSecureString('account_auth_admin_token_v1'),
        'main-restart-admin-token',
      );
      expect(
        LocalDatabaseService.getSecureString('account_auth_account_token_v1'),
        'main-restart-account-token',
      );
      expect(
        LocalDatabaseService.getSecureString('account_auth_refresh_token_v1'),
        'main-restart-refresh-token',
      );
      expect(AccountAuthCache.load()?.accountToken, 'main-restart-account-token');
      await tester.pumpWidget(const SizedBox.shrink());
    });

    test('AUD-T01C-W16-AUX-061 incomplete direct bootstrap clears remembered login on restart', () async {
      // AUD-T01C-W16-AUX-061-RESTART: initialize a new store from persisted incomplete bootstrap state.
      // AUD-T01C-W16-AUX-061-RESTART-AXIS: rehydrate session state from fresh AppStore object.
      // AUD-T01C-W16-AUX-061-PHYSICAL: startup clears saved session flags but preserves user data.
      // AUD-T01C-W16-AUX-061-INVALID: completed bootstrap keeps the remembered login.
      // AUD-T01C-W16-AUX-061-CROSS: Direct settings and security session restoration interact.
      final ownerId = store.security.storeOwnerUser!.id;
      expect(store.security.rememberLogin, isTrue);
      final clientIdentity = store.runtime.identity.copyWith(
        deviceRole: DeviceRole.client,
        syncMode: SyncMode.directConnected,
        activeSyncTransport: 'direct',
        hostDeviceId: 'w16-host-device',
      );
      await LocalDatabaseService.setString(
        'app_identity_v1',
        jsonEncode(clientIdentity.toJson()),
      );
      await const DirectSyncSettings(
        apiBaseUrl: 'https://w16.example.invalid',
        peerDeviceId: 'w16-host-device',
        setupComplete: false,
      ).save();

      await support.shutdownPhase5SqliteStoreForTesting();
      await _reopenValidatedSqlite();
      final restarted = AppStore();
      try {
        await restarted.runtime.initialize();
        expect(restarted.runtime.identity.isClient, isTrue);
        expect(restarted.security.activeUser, isNull);
        expect(restarted.security.rememberLogin, isFalse);
        expect(
          (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
              .any((item) => item.username == 'owner'),
          isTrue,
        );
      } finally {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      }

      await LocalDatabaseService.setString('remember_login_v1', 'true');
      await LocalDatabaseService.setString(
        'active_user_v1',
        ownerId,
      );
      await const DirectSyncSettings(
        apiBaseUrl: 'https://w16.example.invalid',
        peerDeviceId: 'w16-host-device',
        setupComplete: true,
      ).save();
      await LocalDatabaseService.flushPendingWrites();
      await LocalDatabaseService.resetForTesting();
      await _reopenValidatedSqlite();
      final completedRestart = AppStore();
      try {
        await completedRestart.runtime.initialize();
        expect(completedRestart.security.activeUser?.id, ownerId);
      } finally {
        await completedRestart.runtime.prepareForShutdown();
        completedRestart.dispose();
      }
    });

    testWidgets('AUD-T01C-W16-AUX-008 account dashboard shows cached identity and disables unsafe recovery', (tester) async {
      // AUD-T01C-W16-AUX-008-NORMAL: render identity, plan and account details.
      // AUD-T01C-W16-AUX-008-INVALID: absent labels/status fall back without crashing.
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      final cache = AccountAuthCache(
        mode: 'account',
        accountId: 'w16-account-view',
        storeId: 'ST-W16VIEW',
        branchId: 'BR-W16VIEW',
        subscriptionStatus: 'active',
        username: 'w16_owner',
        loginName: 'w16_owner@sample',
        storeName: 'W16 Sample Store',
        storeSlug: 'w16-sample',
        devicesLimit: 4,
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: StoreAccountDashboardPage(
          store: store,
          cache: cache,
          hasStoreIdentity: false,
          hasLocalStoreData: true,
          canRecoverStoreData: false,
          onRecoverStoreIdentity: () {},
          onRecoverStoreData: () async {},
          onLogout: () async {},
          onLocaleChanged: (_) {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('W16 Sample Store'), findsOneWidget);
      expect(find.text('w16_owner@sample'), findsOneWidget);
      expect(find.text('ST-W16VIEW'), findsOneWidget);
      final recover = find.widgetWithText(FilledButton, 'Recover Store Identity');
      expect(recover, findsOneWidget);
      expect(tester.widget<FilledButton>(recover).onPressed, isNull);
      final emptyCache = cache.copyWith(
        storeName: '',
        storeSlug: '',
        username: '',
        loginName: '',
        subscriptionStatus: '',
      );
      await tester.pumpWidget(MaterialApp(
        locale: const Locale('en'),
        localizationsDelegates: const [
          AppLocalizations.delegate,
          GlobalMaterialLocalizations.delegate,
          GlobalWidgetsLocalizations.delegate,
          GlobalCupertinoLocalizations.delegate,
        ],
        supportedLocales: const [Locale('en'), Locale('ar')],
        home: StoreAccountDashboardPage(
          store: store,
          cache: emptyCache,
          hasStoreIdentity: true,
          hasLocalStoreData: false,
          canRecoverStoreData: false,
          onRecoverStoreIdentity: () {},
          onRecoverStoreData: () async {},
          onLogout: () async {},
          onLocaleChanged: (_) {},
        ),
      ));
      await tester.pumpAndSettle();
      expect(find.text('Your store'), findsOneWidget);
      expect(find.text('Unknown'), findsWidgets);
    });

    testWidgets('AUD-T01C-W16-SEC-012 owner password UI authorizes before remote and local update', (tester) async {
      // AUD-T01C-W16-SEC-012-CROSS: a remote success updates the matching local owner.
      // AUD-T01C-W16-SEC-012-PERMISSION-DENIAL: wrong current password makes no remote request.
      tester.view.physicalSize = const Size(1280, 1000);
      tester.view.devicePixelRatio = 1;
      addTearDown(tester.view.resetPhysicalSize);
      addTearDown(tester.view.resetDevicePixelRatio);
      var requestCount = 0;
      Map<String, dynamic>? receivedBody;
      final client = MockClient((request) async {
        requestCount += 1;
        expect(request.method, 'POST');
        expect(request.url.path, '/api/account/change-password');
        expect(request.headers['authorization'], 'Bearer w16-account-token');
        receivedBody = jsonDecode(request.body) as Map<String, dynamic>;
        return http.Response(
          jsonEncode({
            'ok': true,
            'message': 'Password updated',
            'accountType': 'store_owner',
            'storeId': 'ST-PHASE5',
            'branchId': 'BR-PHASE5',
            'username': 'owner',
            'accountToken': 'w16-rotated-token',
            'refreshToken': 'w16-new-refresh',
          }),
          200,
          headers: {'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://w16-account.invalid',
      ).save();
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'account',
        accountId: 'w16-account',
        storeId: 'ST-PHASE5',
        branchId: 'BR-PHASE5',
        subscriptionStatus: 'active',
        username: 'owner',
        loginName: 'owner@w16',
        accountType: 'store_owner',
        accountToken: 'w16-account-token',
        refreshToken: 'w16-refresh',
      ));
      final cache = AccountAuthCache.load()!;
      await http.runWithClient(() async {
        await tester.pumpWidget(MaterialApp(
          locale: const Locale('en'),
          localizationsDelegates: const [
            AppLocalizations.delegate,
            GlobalMaterialLocalizations.delegate,
            GlobalWidgetsLocalizations.delegate,
            GlobalCupertinoLocalizations.delegate,
          ],
          supportedLocales: const [Locale('en'), Locale('ar')],
          home: StoreAccountDashboardPage(
            store: store,
            cache: cache,
            hasStoreIdentity: true,
            hasLocalStoreData: true,
            canRecoverStoreData: false,
            onRecoverStoreIdentity: () {},
            onRecoverStoreData: () async {},
            onLogout: () async {},
            onLocaleChanged: (_) {},
          ),
        ));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(OutlinedButton, 'Account Settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Change password'));
        await tester.pumpAndSettle();
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), 'WrongOwnerPassword');
        await tester.enterText(fields.at(1), 'OwnerChanged987');
        await tester.enterText(fields.at(2), 'OwnerChanged987');
        await tester.tap(find.widgetWithText(FilledButton, 'Save password'));
        await tester.pumpAndSettle();
        expect(requestCount, 0);
        expect(await store.security.verifyAdminPassword('OwnerPass123'), isTrue);

        await tester.enterText(fields.at(0), 'OwnerPass123');
        await tester.tap(find.widgetWithText(FilledButton, 'Save password'));
        await tester.pumpAndSettle();
        expect(requestCount, 1);
        expect(receivedBody?['currentPassword'], 'OwnerPass123');
        expect(receivedBody?['newPassword'], 'OwnerChanged987');
        expect(await store.security.login('owner', 'OwnerPass123'), isFalse);
        expect(await store.security.login('owner', 'OwnerChanged987'), isTrue);

        await support.shutdownPhase5SqliteStoreForTesting();
        await _reopenValidatedSqlite();
        final restarted = AppStore();
        try {
          await restarted.runtime.initialize();
          await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);
          expect(await restarted.security.login('owner', 'OwnerPass123'), isFalse);
          expect(await restarted.security.login('owner', 'OwnerChanged987'), isTrue);
          final durableOwner = (await BusinessSqliteStore.readUsers(
            SqliteMigrationManager.database!,
          )).singleWhere((user) => user.username == 'owner');
          expect(durableOwner.passwordHash, isNot('OwnerChanged987'));
        } finally {
          await restarted.runtime.prepareForShutdown();
          restarted.dispose();
        }
      }, () => client);
    });

    testWidgets(
      'AUD-T01C-W16-SEC-012-CANDIDATE password dialog disables duplicate submit while remote request is pending',
      (tester) async {
        tester.view.physicalSize = const Size(1280, 1000);
        tester.view.devicePixelRatio = 1;
        addTearDown(tester.view.resetPhysicalSize);
        addTearDown(tester.view.resetDevicePixelRatio);
        final response = Completer<http.Response>();
        var requestCount = 0;
        final client = MockClient((request) async {
          requestCount += 1;
          return response.future;
        });
        addTearDown(client.close);
        await const VpsControlPlaneSettings(
          enabled: true,
          apiBaseUrl: 'https://w16-account-concurrency.invalid',
        ).save();
        await AccountAuthCache.save(const AccountAuthCache(
          mode: 'account',
          accountId: 'w16-account-concurrency',
          storeId: 'ST-PHASE5',
          branchId: 'BR-PHASE5',
          subscriptionStatus: 'active',
          username: 'owner',
          loginName: 'owner@w16',
          accountType: 'store_owner',
          accountToken: 'w16-concurrency-token',
          refreshToken: 'w16-concurrency-refresh',
        ));
        final cache = AccountAuthCache.load()!;

        await http.runWithClient(() async {
          await tester.pumpWidget(MaterialApp(
            locale: const Locale('en'),
            localizationsDelegates: const [
              AppLocalizations.delegate,
              GlobalMaterialLocalizations.delegate,
              GlobalWidgetsLocalizations.delegate,
              GlobalCupertinoLocalizations.delegate,
            ],
            supportedLocales: const [Locale('en'), Locale('ar')],
            home: StoreAccountDashboardPage(
              store: store,
              cache: cache,
              hasStoreIdentity: true,
              hasLocalStoreData: true,
              canRecoverStoreData: false,
              onRecoverStoreIdentity: () {},
              onRecoverStoreData: () async {},
              onLogout: () async {},
              onLocaleChanged: (_) {},
            ),
          ));
          await tester.pumpAndSettle();
          await tester.tap(find.widgetWithText(OutlinedButton, 'Account Settings'));
          await tester.pumpAndSettle();
          await tester.tap(find.text('Change password'));
          await tester.pumpAndSettle();
          final fields = find.byType(TextFormField);
          await tester.enterText(fields.at(0), 'OwnerPass123');
          await tester.enterText(fields.at(1), 'OwnerConcurrent987');
          await tester.enterText(fields.at(2), 'OwnerConcurrent987');
          await tester.tap(find.widgetWithText(FilledButton, 'Save password'));
          await tester.pumpAndSettle();

          expect(requestCount, 1);
          final saveButton = tester.widget<FilledButton>(
            find.widgetWithText(FilledButton, 'Save password'),
          );
          expect(saveButton.onPressed, isNull);
          await tester.tap(find.widgetWithText(FilledButton, 'Save password'));
          await tester.pump();
          expect(requestCount, 1);

          response.complete(http.Response(
            jsonEncode({
              'ok': true,
              'message': 'Password updated',
              'accountType': 'store_owner',
              'storeId': 'ST-PHASE5',
              'branchId': 'BR-PHASE5',
              'username': 'owner',
              'accountToken': 'w16-concurrency-rotated-token',
              'refreshToken': 'w16-concurrency-new-refresh',
            }),
            200,
            headers: {'content-type': 'application/json'},
          ));
          await tester.pumpAndSettle();
          expect(requestCount, 1);
        }, () => client);
      },
    );
  });
}
