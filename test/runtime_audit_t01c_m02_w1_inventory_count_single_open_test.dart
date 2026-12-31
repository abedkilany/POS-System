import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/user_role.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  // Static T01c witness only; execution evidence remains NOT_RUN.
  test(
    'AUD-T01C-M02-W1-INV-012 second open count session is rejected',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.applySessionUser(
        activeUser: const AppUser(
          id: 'm02-w1-single-count-manager',
          fullName: 'Count manager',
          username: 'm02-w1-single-count-manager',
          passwordHash: '',
          roleId: 'm02-w1-single-count-manager',
        ),
        currentRole: 'm02-w1-single-count-manager',
        permissions: const <String>{AppPermission.inventoryCountsManage},
        rememberLogin: false,
      );
      final first = await store.inventory.createInventoryCountSession(
        notes: 'M02 W1 only active count fixture',
      );
      final database = SqliteMigrationManager.database!;
      final before = await database.customSelect(
        "SELECT id FROM inventory_counts WHERE status = 'open'",
      ).get();
      expect(
        before.map((row) => row.read<String>('id')).toList(),
        <String>[first.id],
      );

      await expectLater(
        store.inventory.createInventoryCountSession(
          notes: 'M02 W1 rejected duplicate open session',
        ),
        throwsStateError,
      );

      expect(store.inventory.inventoryCountSessions, hasLength(1));
      expect(store.inventory.activeInventoryCountSession?.id, first.id);
      expect(first.notes, 'M02 W1 only active count fixture');
      final after = await database.customSelect(
        "SELECT id FROM inventory_counts WHERE status = 'open'",
      ).get();
      expect(after, hasLength(before.length));
      expect(
        after.map((row) => row.read<String>('id')).toList(),
        <String>[first.id],
      );
      final durableSession = await database.customSelect(
        "SELECT id, notes, status FROM inventory_counts WHERE status = 'open'",
      ).getSingle();
      expect(durableSession.read<String>('id'), first.id);
      expect(
        durableSession.read<String>('notes'),
        'M02 W1 only active count fixture',
      );
      expect(durableSession.read<String>('status'), 'open');
      final rejectedRows = await database.customSelect(
        'SELECT id FROM inventory_counts WHERE notes = ?',
        variables: const <Variable<Object>>[
          Variable<String>('M02 W1 rejected duplicate open session'),
        ],
      ).get();
      expect(rejectedRows, isEmpty);
    },
  );
}
