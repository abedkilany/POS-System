import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/services/permission_service.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-SEC-007-RI-01 repeated exact role create keeps one role but records create and update events',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const role = UserRole(
        id: 'm02-w3-role-replay',
        name: 'M02 Replay Supervisor',
        permissions: <String>{AppPermission.salesView, AppPermission.inventoryView},
      );

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(role);
      final db = SqliteMigrationManager.database!;
      final createCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM pending_sync_changes "
        "WHERE entity_type = 'role' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(role.id)],
      ).getSingle();
      expect(createCount.read<int>('n'), 1);

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(role);

      final inMemory = store.security.roleById(role.id)!;
      expect(inMemory.name, role.name);
      expect(inMemory.permissions, role.permissions);
      final durableRole = (await BusinessSqliteStore.readRoles(db))
          .singleWhere((item) => item.id == role.id);
      expect(durableRole.name, role.name);
      expect(durableRole.permissions, role.permissions);

      final events = await db.customSelect(
        "SELECT operation, payload_json FROM pending_sync_changes "
        "WHERE entity_type = 'role' AND entity_id = ? ORDER BY sequence",
        variables: <Variable<Object>>[Variable<String>(role.id)],
      ).get();
      expect(events, hasLength(2));
      expect(events.map((row) => row.read<String>('operation')).toList(),
          <String>['create', 'update']);
      for (final row in events) {
        final payload =
            jsonDecode(row.read<String>('payload_json')) as Map<String, dynamic>;
        expect(payload['id'], role.id);
        expect(payload['name'], role.name);
        expect((payload['permissions'] as List<dynamic>).toSet(),
            role.permissions);
      }
    },
  );

  test(
    'AUD-T01C-M02-W3-SEC-008-RI-01 repeated exact role edit records two update events',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const original = UserRole(
        id: 'm02-w3-role-edit-replay',
        name: 'M02 Original Role',
        permissions: <String>{AppPermission.salesView},
      );
      const edited = UserRole(
        id: 'm02-w3-role-edit-replay',
        name: 'M02 Edited Role',
        permissions: <String>{AppPermission.inventoryView},
      );

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(original);
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(edited);
      final db = SqliteMigrationManager.database!;
      final before = await db.customSelect(
        "SELECT COUNT(*) AS n FROM pending_sync_changes "
        "WHERE entity_type = 'role' AND entity_id = ? AND operation = 'update'",
        variables: <Variable<Object>>[Variable<String>(edited.id)],
      ).getSingle();

      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      await store.security.addOrUpdateRole(edited);
      final durable = (await BusinessSqliteStore.readRoles(db))
          .singleWhere((item) => item.id == edited.id);
      expect(durable.name, edited.name);
      expect(durable.permissions, edited.permissions);

      final updates = await db.customSelect(
        "SELECT payload_json FROM pending_sync_changes "
        "WHERE entity_type = 'role' AND entity_id = ? AND operation = 'update' "
        'ORDER BY sequence',
        variables: <Variable<Object>>[Variable<String>(edited.id)],
      ).get();
      expect(updates, hasLength(before.read<int>('n') + 1));
      expect(updates, hasLength(2));
      for (final row in updates) {
        final payload =
            jsonDecode(row.read<String>('payload_json')) as Map<String, dynamic>;
        expect(payload['id'], edited.id);
        expect(payload['name'], edited.name);
        expect((payload['permissions'] as List<dynamic>).toSet(),
            edited.permissions);
      }
    },
  );
}
