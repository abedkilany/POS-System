import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _authorize(AppStore store, SensitiveAction action) async {
  expect(
    await store.security.authorizeSensitiveAction(
      action: action,
      password: 'OwnerPass123',
    ),
    isTrue,
  );
}

Future<int> _deleteEventCount(String entityType, String entityId) async {
  final result = await SqliteMigrationManager.database!.customSelect(
    'SELECT COUNT(*) AS n FROM sync_events '
    'WHERE entity_type = ? AND entity_id = ? AND operation = ?',
    variables: <Variable<Object>>[
      Variable<String>(entityType),
      Variable<String>(entityId),
      Variable<String>('delete'),
    ],
  ).getSingle();
  return result.read<int>('n');
}

Future<Map<String, dynamic>> _deleteEventPayload(
  String entityType,
  String entityId,
) async {
  final result = await SqliteMigrationManager.database!.customSelect(
    'SELECT payload_json FROM sync_events '
    'WHERE entity_type = ? AND entity_id = ? AND operation = ?',
    variables: <Variable<Object>>[
      Variable<String>(entityType),
      Variable<String>(entityId),
      Variable<String>('delete'),
    ],
  ).getSingle();
  return jsonDecode(result.read<String>('payload_json'))
      as Map<String, dynamic>;
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-SEC-006-RI-01 repeated user delete does not duplicate durable effects',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const user = AppUser(
        id: 'm02-w2-delete-retry-user',
        fullName: 'Retry Delete User',
        username: 'm02_w2_retry_delete_user',
        passwordHash: '',
        roleId: 'admin',
      );
      await _authorize(store, SensitiveAction.usersManage);
      await store.security.addOrUpdateUser(user, password: 'StaffPass123');
      await _authorize(store, SensitiveAction.usersManage);
      await store.security.deleteUser(user.id);

      expect(await _deleteEventCount('user', user.id), 1);
      expect(store.security.users.any((item) => item.id == user.id), isFalse);
      expect(
        (await BusinessSqliteStore.readUsers(SqliteMigrationManager.database!))
            .any((item) => item.id == user.id),
        isFalse,
      );

      await _authorize(store, SensitiveAction.usersManage);
      await expectLater(
        store.security.deleteUser(user.id),
        throwsA(isA<StateError>()),
      );
      expect(await _deleteEventCount('user', user.id), 1);
      expect(store.security.users.any((item) => item.id == user.id), isFalse);
    },
  );

  test(
    'AUD-T01C-M02-W2-SEC-009-RI-01 repeated role delete does not duplicate durable effects',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const role = UserRole(
        id: 'm02-w2-delete-retry-role',
        name: 'Retry Delete Role',
        permissions: <String>{AppPermission.salesView},
      );
      await _authorize(store, SensitiveAction.rolesManage);
      await store.security.addOrUpdateRole(role);
      await _authorize(store, SensitiveAction.rolesManage);
      await store.security.deleteRole(role.id);

      expect(await _deleteEventCount('role', role.id), 1);
      final payload = await _deleteEventPayload('role', role.id);
      expect(payload['id'], role.id);
      expect(payload['name'], role.name);
      expect(payload['permissions'], contains(AppPermission.salesView));
      expect(store.security.roleById(role.id), isNull);
      expect(
        (await BusinessSqliteStore.readRoles(SqliteMigrationManager.database!))
            .any((item) => item.id == role.id),
        isFalse,
      );

      await _authorize(store, SensitiveAction.rolesManage);
      await expectLater(
        store.security.deleteRole(role.id),
        throwsA(isA<StateError>()),
      );
      expect(await _deleteEventCount('role', role.id), 1);
      expect(store.security.roleById(role.id), isNull);
    },
  );
}
