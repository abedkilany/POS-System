import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/services/permission_service.dart';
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
}
