import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-SET-009-FA-01 failed device-name write leaves cache ahead of SQLite',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final db = SqliteMigrationManager.database!;
      final beforeRow = await db.customSelect(
        "SELECT value FROM settings WHERE key = 'app_identity_v1'",
      ).getSingle();
      final beforeMirrorRow = await db.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
      ).getSingle();
      final beforeIdentity =
          jsonDecode(beforeRow.read<String>('value')) as Map<String, dynamic>;
      final beforeMirror =
          jsonDecode(beforeMirrorRow.read<String>('value'))
              as Map<String, dynamic>;
      final beforeEventCount = await db.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events "
        "WHERE entity_type = 'app_identity' AND entity_id = ? "
        "AND operation = 'update'",
        variables: <Variable<Object>>[
          Variable<String>(store.runtime.identity.deviceId),
        ],
      ).getSingle();
      await db.customStatement('''
        CREATE TRIGGER w2_reject_device_name_write
        BEFORE INSERT ON settings
        WHEN NEW.key = 'app_identity_v1'
        BEGIN
          SELECT RAISE(ABORT, 'injected device-name settings failure');
        END
      ''');

      try {
        await expectLater(
          store.runtime.updateDeviceName('Failure Candidate Device'),
          throwsA(anything),
        );

        expect(
          store.runtime.identity.deviceName,
          'Failure Candidate Device',
          reason: 'the owner mutates the cached identity before its SQLite write',
        );
        final afterRow = await db.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).getSingle();
        final afterIdentity =
            jsonDecode(afterRow.read<String>('value')) as Map<String, dynamic>;
        expect(afterIdentity, beforeIdentity);
        final afterMirrorRow = await db.customSelect(
          "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
        ).getSingle();
        expect(
          jsonDecode(afterMirrorRow.read<String>('value')),
          beforeMirror,
        );
        final afterEventCount = await db.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events "
          "WHERE entity_type = 'app_identity' AND entity_id = ? "
          "AND operation = 'update'",
          variables: <Variable<Object>>[
            Variable<String>(store.runtime.identity.deviceId),
          ],
        ).getSingle();
        expect(
          afterEventCount.read<int>('n'),
          beforeEventCount.read<int>('n'),
          reason: 'the failed settings write occurs before sync event creation',
        );
      } finally {
        await db.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_device_name_write',
        );
      }
      await store.runtime.reloadAllAfterDatabaseChange();
      expect(
        store.runtime.identity.deviceName,
        beforeIdentity['deviceName'],
      );
    },
  );
}
