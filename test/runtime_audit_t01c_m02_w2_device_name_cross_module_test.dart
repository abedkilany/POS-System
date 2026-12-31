import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-SET-009-X-01 device name reaches the durable identity sync event',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.runtime.updateDeviceName('Front Cash Register');

      expect(store.runtime.identity.deviceName, 'Front Cash Register');
      final db = SqliteMigrationManager.database!;
      final identityRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
      ).getSingle();
      final durableIdentity =
          jsonDecode(identityRow.read<String>('value')) as Map<String, dynamic>;
      expect(durableIdentity['deviceName'], 'Front Cash Register');

      final event = await db.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'app_identity' AND entity_id = ? "
        "AND operation = 'update' ORDER BY sequence DESC LIMIT 1",
        variables: <Variable<Object>>[
          Variable<String>(store.runtime.identity.deviceId),
        ],
      ).getSingle();
      final payload =
          jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>;
      expect(payload['deviceName'], 'Front Cash Register');
    },
  );

  test(
    'AUD-T01C-M02-W2-SET-009-R-01 device name and sync event survive SQLite and AppStore reopen',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.runtime.updateDeviceName('Warehouse Tablet');

      await support.shutdownPhase5SqliteStoreForTesting();
      final status =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(status.sqliteFoundationReady, isTrue);
      await LocalDatabaseService.useSqliteDatabaseForTesting(
        SqliteMigrationManager.database!,
      );
      await LocalDatabaseService.initialize();
      final restarted = AppStore();
      addTearDown(() async {
        await restarted.runtime.prepareForShutdown();
        restarted.dispose();
      });
      await restarted.runtime.initialize(hydrateHeavyData: false);
      await restarted.runtime.ensureHeavyDataLoaded(failOnError: true);

      expect(restarted.runtime.identity.deviceName, 'Warehouse Tablet');
      final db = SqliteMigrationManager.database!;
      final event = await db.customSelect(
        "SELECT payload_json FROM sync_events "
        "WHERE entity_type = 'app_identity' AND entity_id = ? "
        "AND operation = 'update' ORDER BY sequence DESC LIMIT 1",
        variables: <Variable<Object>>[
          Variable<String>(restarted.runtime.identity.deviceId),
        ],
      ).getSingle();
      final payload =
          jsonDecode(event.read<String>('payload_json')) as Map<String, dynamic>;
      expect(payload['deviceName'], 'Warehouse Tablet');
    },
  );
}
