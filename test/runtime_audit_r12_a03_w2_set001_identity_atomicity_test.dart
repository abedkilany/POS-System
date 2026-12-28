import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/core/sync_unified/sync_device_state.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R12-A03-W2-SET-001-FAILURE failed setup sync-state write keeps '
    'identity and transport preimages',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      try {
        final identityBefore = store.runtime.identity;
        final durableIdentityBefore =
            LocalDatabaseService.getString('app_identity_v1');
        final syncStateBefore = SyncDeviceStateStore.load(identityBefore);
        final durableSyncStateBefore = LocalDatabaseService.getString(
          'host_authoritative_sync_device_state_v1',
        );
        final identityChangeIdsBefore = store.sync.changes
            .where((change) => change.entityType == 'app_identity')
            .map((change) => change.id)
            .toList(growable: false);

        await database.customStatement('''
          CREATE TEMP TRIGGER r12_a03_w2_reject_setup_transport_write
          BEFORE INSERT ON settings
          WHEN NEW.key = 'host_authoritative_sync_device_state_v1'
          BEGIN
            SELECT RAISE(ABORT, 'injected R12 A03 W2 setup transport failure');
          END
        ''');
        try {
          await expectLater(
            store.runtime.updateIdentityDuringSetup(
              identityBefore.copyWith(
                storeId: 'r12-a03-w2-set001',
                branchId: 'setup-branch',
              ),
            ),
            throwsA(
              predicate<Object>(
                (error) => error
                    .toString()
                    .contains('injected R12 A03 W2 setup transport failure'),
              ),
            ),
          );
        } finally {
          await database.customStatement(
            'DROP TRIGGER IF EXISTS r12_a03_w2_reject_setup_transport_write',
          );
        }

        expect(store.runtime.identity, identityBefore);
        expect(
          LocalDatabaseService.getString('app_identity_v1'),
          durableIdentityBefore,
        );
        expect(
          SyncDeviceStateStore.load(identityBefore).toJson(),
          syncStateBefore.toJson(),
        );
        expect(
          LocalDatabaseService.getString(
            'host_authoritative_sync_device_state_v1',
          ),
          durableSyncStateBefore,
        );
        expect(
          store.sync.changes
              .where((change) => change.entityType == 'app_identity')
              .map((change) => change.id)
              .toList(growable: false),
          identityChangeIdsBefore,
        );
      } finally {
        await support.shutdownPhase5SqliteStoreForTesting();
      }
    },
  );
}
