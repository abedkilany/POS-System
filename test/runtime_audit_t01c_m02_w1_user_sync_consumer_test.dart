import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

Future<void> _authorize(AppStore store, String action) async {
  await store.security.authorizeSensitiveAction(
    action: action,
    password: 'OwnerPass123',
  );
}

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test('M02-W1 authorized user update reaches role, SQLite, and sync consumer', () async {
    final store = await support.readyPhase5SqliteStore();
    const roleId = 'm02-w1-cross-module-role';
    const userId = 'm02-w1-cross-module-user';
    await _authorize(store, SensitiveAction.rolesManage);
    await store.security.addOrUpdateRole(const UserRole(
      id: roleId,
      name: 'M02 W1 Cashier',
      permissions: {AppPermission.salesCreate},
    ));

    await _authorize(store, SensitiveAction.usersManage);
    await store.security.addOrUpdateUser(
      const AppUser(
        id: userId,
        fullName: 'M02 W1 Cashier',
        username: 'm02_w1_cashier',
        passwordHash: '',
        roleId: roleId,
        extraPermissions: {},
        deniedPermissions: {},
      ),
      password: 'CashierPass123',
    );

    final cached = store.security.users.singleWhere((user) => user.id == userId);
    expect(cached.roleId, roleId);
    expect(
      store.security.roleById(roleId)?.permissions,
      contains(AppPermission.salesCreate),
    );
    final durableUsers = await BusinessSqliteStore.readUsers(
      SqliteMigrationManager.database!,
    );
    final durable = durableUsers.singleWhere((user) => user.id == userId);
    expect(durable.username, 'm02_w1_cashier');
    expect(durable.roleId, roleId);
    final syncChange = store.sync.changes.lastWhere(
      (change) => change.entityType == 'user' && change.entityId == userId,
    );
    expect(syncChange.payload['id'], userId);
    expect(syncChange.payload['roleId'], roleId);
    expect(syncChange.payload['username'], 'm02_w1_cashier');
    final pendingSync = await SqliteMigrationManager.database!.customSelect(
      'SELECT operation, payload_json FROM pending_sync_changes '
      'WHERE entity_type = ? AND entity_id = ?',
      variables: <Variable<Object>>[
        const Variable<String>('user'),
        const Variable<String>(userId),
      ],
    ).get();
    final createEvent = pendingSync.singleWhere(
      (row) => row.read<String>('operation') == 'create',
    );
    final createPayload =
        jsonDecode(createEvent.read<String>('payload_json')) as Map<String, dynamic>;
    expect(createPayload['id'], userId);
    expect(createPayload['roleId'], roleId);
    expect(createPayload['username'], 'm02_w1_cashier');
  });
}
