import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-SET-015 repeated negative-cash setting records both updates',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final desired = store.runtime.profile.copyWith(
        allowNegativeCashBalance: true,
      );
      final db = SqliteMigrationManager.database!;
      final before = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();

      await store.runtime.updateStoreProfile(desired);
      await store.runtime.updateStoreProfile(desired);

      expect(store.runtime.profile.allowNegativeCashBalance, isTrue);
      final after = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();
      expect(after.read<int>('n') - before.read<int>('n'), 2);
      final storedRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      final stored = jsonDecode(storedRow.read<String>('value'))
          as Map<String, dynamic>;
      expect(stored['allowNegativeCashBalance'], isTrue);
      final event = await db.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update' ORDER BY sequence DESC LIMIT 1",
      ).getSingle();
      final payload = jsonDecode(event.read<String>('payload_json'))
          as Map<String, dynamic>;
      expect(payload['allowNegativeCashBalance'], isTrue);
    },
  );

  test(
    'AUD-T01C-M02-W2-SET-014 repeated negative-stock setting records both updates',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final desired = store.runtime.profile.copyWith(allowNegativeStock: true);
      final db = SqliteMigrationManager.database!;
      final before = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();

      await store.runtime.updateStoreProfile(desired);
      await store.runtime.updateStoreProfile(desired);

      expect(store.runtime.profile.allowNegativeStock, isTrue);
      final after = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update'",
      ).getSingle();
      expect(after.read<int>('n') - before.read<int>('n'), 2);
      final storedRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'store_profile_v5'",
      ).getSingle();
      final stored = jsonDecode(storedRow.read<String>('value'))
          as Map<String, dynamic>;
      expect(stored['allowNegativeStock'], isTrue);
      final event = await db.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'store_profile' AND entity_id = 'store' "
        "AND operation = 'update' ORDER BY sequence DESC LIMIT 1",
      ).getSingle();
      final payload = jsonDecode(event.read<String>('payload_json'))
          as Map<String, dynamic>;
      expect(payload['allowNegativeStock'], isTrue);
    },
  );
}
