import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/sensitive_action.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W3-SEC-007-I-01 blank role name is rejected before state or sync mutation',
    () async {
      final store = await support.readyPhase5SqliteStore();
      expect(
        await store.security.authorizeSensitiveAction(
          action: SensitiveAction.rolesManage,
          password: 'OwnerPass123',
        ),
        isTrue,
      );
      final database = SqliteMigrationManager.database!;
      const invalidRole = UserRole(
        id: 'm02-w3-invalid-blank-role',
        name: '   ',
        permissions: <String>{AppPermission.salesView},
      );
      final rolesBefore = store.security.roles
          .map((role) => role.id)
          .toSet();

      await expectLater(
        store.security.addOrUpdateRole(invalidRole),
        throwsArgumentError,
      );

      expect(
        store.security.roles.map((role) => role.id).toSet(),
        rolesBefore,
      );
      expect(store.security.roleById(invalidRole.id), isNull);
      final durableRoles = await BusinessSqliteStore.readRoles(database);
      expect(durableRoles.any((role) => role.id == invalidRole.id), isFalse);
      final syncEvents = await database.customSelect(
        "SELECT entity_id FROM pending_sync_changes WHERE entity_type = 'role' AND entity_id = ?",
        variables: <Variable<Object>>[Variable<String>(invalidRole.id)],
      ).get();
      expect(syncEvents, isEmpty);
    },
  );
}
