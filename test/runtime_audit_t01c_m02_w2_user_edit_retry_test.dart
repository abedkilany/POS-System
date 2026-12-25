import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';
import 'package:ventio/models/sensitive_action.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-SEC-005-RI-01 replaying one user edit records two update events',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.authorizeSensitiveAction(
        action: SensitiveAction.usersManage,
        password: 'OwnerPass123',
      );
      const original = AppUser(
        id: 'w2-replayed-edit-user',
        fullName: 'Before',
        username: 'w2_replayed_edit_user',
        passwordHash: '',
        roleId: 'admin',
      );
      await store.security.addOrUpdateUser(
        original,
        password: 'ReplayEditPass123',
      );
      final saved = store.security.users.singleWhere(
        (item) => item.id == original.id,
      );
      final sameEdit = saved.copyWith(
        fullName: 'After',
        username: 'w2_replayed_edit_after',
      );
      final database = SqliteMigrationManager.database!;
      final before = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'user' AND entity_id = ? AND operation = 'update'",
        variables: <Variable<Object>>[Variable<String>(original.id)],
      ).getSingle();

      await store.security.addOrUpdateUser(sameEdit);
      await store.security.addOrUpdateUser(sameEdit);

      final persisted = (await BusinessSqliteStore.readUsers(database))
          .singleWhere((item) => item.id == original.id);
      expect(persisted.fullName, 'After');
      expect(persisted.username, 'w2_replayed_edit_after');
      final events = await database.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'user' AND entity_id = ? AND operation = 'update' "
        'ORDER BY created_at, id',
        variables: <Variable<Object>>[Variable<String>(original.id)],
      ).get();
      expect(events.length, before.read<int>('n') + 2);
      final payloads = events
          .map((row) => jsonDecode(row.read<String>('payload_json')) as Map)
          .toList(growable: false);
      expect(payloads, everyElement(containsPair('fullName', 'After')));
      expect(
        payloads,
        everyElement(containsPair('username', 'w2_replayed_edit_after')),
      );
      final mutationIds = payloads
          .map((payload) =>
              (payload['_syncV2'] as Map)['clientMutationId'] as String)
          .toSet();
      expect(mutationIds, hasLength(2));
    },
  );
}
