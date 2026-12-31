import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/permission_service.dart';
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
    'AUD-T01C-M02-W3-SEC-007-N-01 authorized role create persists role and sync change',
    () async {
      final store = await support.readyPhase5SqliteStore();
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      const role = UserRole(
        id: 'm02-w3-role-create-normal',
        name: 'M02 Evidence Supervisor',
        permissions: <String>{AppPermission.salesView, AppPermission.inventoryView},
      );

      await store.security.addOrUpdateRole(role);

      final inMemory = store.security.roleById(role.id)!;
      expect(inMemory.name, role.name);
      expect(inMemory.permissions, role.permissions);
      final db = SqliteMigrationManager.database!;
      final durable = await BusinessSqliteStore.readRoles(db);
      final durableRole = durable.singleWhere((item) => item.id == role.id);
      expect(durableRole.name, role.name);
      expect(durableRole.permissions, role.permissions);
      final sync = await db.customSelect(
        "SELECT entity_id, operation FROM pending_sync_changes "
        "WHERE entity_type = 'role' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(role.id)],
      ).getSingle();
      expect(sync.read<String>('entity_id'), role.id);
      expect(sync.read<String>('operation'), 'create');
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      const staff = AppUser(
        id: 'm02-w3-role-linked-user',
        fullName: 'M02 Role Linked User',
        username: 'm02-w3-role-linked',
        passwordHash: '',
        roleId: 'm02-w3-role-create-normal',
      );
      await store.security.addOrUpdateUser(staff, password: 'StaffPass123');
      final linkedUser = (await BusinessSqliteStore.readUsers(db))
          .singleWhere((user) => user.id == staff.id);
      expect(linkedUser.roleId, role.id);
      expect(
        const PermissionService().hasPermission(
          user: linkedUser,
          roles: durable,
          permission: AppPermission.inventoryView,
        ),
        isTrue,
      );
    },
  );

  test(
    'AUD-T01C-M02-W3-SEC-007-P-01 role create without roles permission has no effects',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w3-role-create-reader',
          fullName: 'M02 Role Reader',
          username: 'm02-w3-role-reader',
          passwordHash: '',
          roleId: 'm02-w3-role-reader',
        ),
        currentRole: 'M02 Role Reader',
        permissions: const <String>{AppPermission.rolesView},
        rememberLogin: false,
      );
      const role = UserRole(
        id: 'm02-w3-role-create-denied',
        name: 'M02 Denied Role',
        permissions: <String>{AppPermission.salesView},
      );

      await expectLater(
        store.security.addOrUpdateRole(role),
        throwsA(isA<StateError>()),
      );

      expect(store.security.roleById(role.id), isNull);
      final db = SqliteMigrationManager.database!;
      final durable = await BusinessSqliteStore.readRoles(db);
      expect(durable.any((item) => item.id == role.id), isFalse);
      final syncCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM pending_sync_changes "
        "WHERE entity_type = 'role' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(role.id)],
      ).getSingle();
      expect(syncCount.read<int>('n'), 0);
    },
  );

  test(
    'AUD-T01C-M02-W3-SEC-008-X-01 edited role permissions reach assigned user',
    () async {
      final store = await support.readyPhase5SqliteStore();
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      const role = UserRole(
        id: 'm02-w3-role-edit-cross-module',
        name: 'M02 Cross Module Role',
        permissions: <String>{AppPermission.salesView},
      );
      await store.security.addOrUpdateRole(role);
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      const staff = AppUser(
        id: 'm02-w3-role-edit-linked-user',
        fullName: 'M02 Role Edit Linked User',
        username: 'm02-w3-role-edit-linked',
        passwordHash: '',
        roleId: 'm02-w3-role-edit-cross-module',
      );
      await store.security.addOrUpdateUser(staff, password: 'StaffPass123');

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(
        role.copyWith(permissions: <String>{AppPermission.inventoryView}),
      );

      final db = SqliteMigrationManager.database!;
      final durableRoles = await BusinessSqliteStore.readRoles(db);
      final durableRole = durableRoles.singleWhere((item) => item.id == role.id);
      final durableUsers = await BusinessSqliteStore.readUsers(db);
      final linkedUser = durableUsers.singleWhere((user) => user.id == staff.id);
      expect(linkedUser.roleId, role.id);
      expect(
        const PermissionService().hasPermission(
          user: linkedUser,
          roles: durableRoles,
          permission: AppPermission.inventoryView,
        ),
        isTrue,
      );
      expect(
        const PermissionService().hasPermission(
          user: linkedUser,
          roles: durableRoles,
          permission: AppPermission.salesView,
        ),
        isFalse,
      );
      expect(durableRole.permissions, <String>{AppPermission.inventoryView});
    },
  );

  test(
    'AUD-T01C-M02-W3-SEC-005-P-01 user edit without manage permission has no effects',
    () async {
      final store = await support.readyPhase5SqliteStore();
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.usersManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      const target = AppUser(
        id: 'm02-w3-user-edit-denied',
        fullName: 'M02 User Before',
        username: 'm02-w3-user-edit-denied',
        passwordHash: '',
        roleId: 'admin',
      );
      await store.security.addOrUpdateUser(target, password: 'StaffPass123');
      final db = SqliteMigrationManager.database!;
      final beforeSync = await db.customSelect(
        "SELECT COUNT(*) AS n FROM pending_sync_changes "
        "WHERE entity_type = 'user' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(target.id)],
      ).getSingle();
      final beforeSyncCount = beforeSync.read<int>('n');

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      const readerRole = UserRole(
        id: 'm02-w3-user-edit-reader-role',
        name: 'M02 User Edit Reader',
        permissions: <String>{AppPermission.usersView},
      );
      await store.security.addOrUpdateRole(readerRole);
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w3-user-edit-reader',
          fullName: 'M02 User Reader',
          username: 'm02-w3-user-edit-reader',
          passwordHash: '',
          roleId: 'm02-w3-user-edit-reader-role',
        ),
        currentRole: 'M02 User Reader',
        permissions: const <String>{AppPermission.usersView},
        rememberLogin: false,
      );
      expect(store.security.hasPermission(AppPermission.usersManage), isFalse);
      await expectLater(
        store.security.addOrUpdateUser(
          target.copyWith(fullName: 'M02 Unauthorized Change'),
        ),
        throwsA(isA<StateError>()),
      );

      expect(
        store.security.users
            .singleWhere((user) => user.id == target.id)
            .fullName,
        target.fullName,
      );
      final persisted = (await BusinessSqliteStore.readUsers(db))
          .singleWhere((user) => user.id == target.id);
      expect(persisted.fullName, target.fullName);
      final afterSync = await db.customSelect(
        "SELECT COUNT(*) AS n FROM pending_sync_changes "
        "WHERE entity_type = 'user' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(target.id)],
      ).getSingle();
      expect(afterSync.read<int>('n'), beforeSyncCount);
    },
  );
}
