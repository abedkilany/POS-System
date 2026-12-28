import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R12-A03-W2-SET-009-FAILURE failed device-name outbox write '
    'preserves identity and event preimages',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      try {
        final identityBefore = store.runtime.identity;
        final durableIdentityBefore =
            LocalDatabaseService.getString('app_identity_v1');
        final identityUpdateIdsBefore = store.sync.changes
            .where((change) =>
                change.entityType == 'app_identity' &&
                change.entityId == identityBefore.deviceId &&
                change.operation == 'update')
            .map((change) => change.id)
            .toList(growable: false);
        final durableIdentityUpdatesBefore = (await database.customSelect(
          '''
            SELECT COUNT(*) AS row_count FROM sync_events
            WHERE entity_type = 'app_identity' AND entity_id = ? AND operation = 'update'
          ''',
          variables: <Variable<Object>>[
            Variable<String>(identityBefore.deviceId),
          ],
        ).getSingle()).read<int>('row_count');
        final durableQueueRowsBefore = (await database.customSelect(
          'SELECT COUNT(*) AS row_count FROM sync_queue',
        ).getSingle()).read<int>('row_count');

        await database.customStatement('''
          CREATE TEMP TRIGGER r12_a03_w2_reject_device_name_event
          BEFORE INSERT ON sync_events
          WHEN NEW.entity_type = 'app_identity'
            AND NEW.entity_id = '${identityBefore.deviceId}'
            AND NEW.operation = 'update'
          BEGIN
            SELECT RAISE(ABORT, 'injected R12 A03 W2 device-name sync failure');
          END
        ''');
        try {
          await expectLater(
            store.runtime.updateDeviceName('R12 A03 W2 Device'),
            throwsA(
              predicate<Object>(
                (error) => error
                    .toString()
                    .contains('injected R12 A03 W2 device-name sync failure'),
              ),
            ),
          );
        } finally {
          await database.customStatement(
            'DROP TRIGGER IF EXISTS r12_a03_w2_reject_device_name_event',
          );
        }

        expect(store.runtime.identity, identityBefore);
        expect(
          LocalDatabaseService.getString('app_identity_v1'),
          durableIdentityBefore,
        );
        expect(
          store.sync.changes
              .where((change) =>
                  change.entityType == 'app_identity' &&
                  change.entityId == identityBefore.deviceId &&
                  change.operation == 'update')
              .map((change) => change.id)
              .toList(growable: false),
          identityUpdateIdsBefore,
        );
        expect(
          (await database.customSelect(
            '''
              SELECT COUNT(*) AS row_count FROM sync_events
              WHERE entity_type = 'app_identity' AND entity_id = ? AND operation = 'update'
            ''',
            variables: <Variable<Object>>[
              Variable<String>(identityBefore.deviceId),
            ],
          ).getSingle()).read<int>('row_count'),
          durableIdentityUpdatesBefore,
        );
        expect(
          (await database.customSelect(
            'SELECT COUNT(*) AS row_count FROM sync_queue',
          ).getSingle()).read<int>('row_count'),
          durableQueueRowsBefore,
        );
      } finally {
        await support.shutdownPhase5SqliteStoreForTesting();
      }
    },
  );
}
