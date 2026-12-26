import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/store_profile.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SET-003-FA-01 rejected branch edit preserves durable profile and sync events',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      const branchId = 'audit-branch-edit-failure';
      final beforeProfile = store.runtime.profile.copyWith(
        branches: const <OrganizationBranch>[
          OrganizationBranch(
            id: branchId,
            name: 'Audit Branch Before',
            code: 'AUD-BEFORE',
          ),
        ],
      );
      await store.runtime.updateStoreProfile(beforeProfile);
      final durableBefore = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'store_profile_v5'",
      ).getSingle();
      final syncBefore = await database.customSelect(
        "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'store_profile'",
      ).getSingle();
      final pendingBefore = await database.customSelect(
        "SELECT COUNT(*) AS n FROM pending_sync_changes WHERE entity_type = 'store_profile'",
      ).getSingle();
      final cachedSyncBefore = store.sync.changes
          .where((item) => item.entityType == 'store_profile')
          .length;

      const trigger = 'audit_m02_w1_reject_branch_edit_profile_write';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON settings
        WHEN NEW.key = 'store_profile_v5'
        BEGIN
          SELECT RAISE(ABORT, 'injected branch edit persistence failure');
        END;
      ''');

      try {
        await expectLater(
          store.runtime.updateStoreProfile(
            store.runtime.profile.copyWith(
              branches: const <OrganizationBranch>[
                OrganizationBranch(
                  id: branchId,
                  name: 'Audit Branch After',
                  code: 'AUD-AFTER',
                ),
              ],
            ),
          ),
          throwsA(anything),
        );

        expect(
          store.runtime.profile.branches,
          const <OrganizationBranch>[
            OrganizationBranch(
              id: branchId,
              name: 'Audit Branch Before',
              code: 'AUD-BEFORE',
            ),
          ],
        );
        final durableAfter = await database.customSelect(
          "SELECT value FROM settings WHERE key = 'store_profile_v5'",
        ).getSingle();
        final syncAfter = await database.customSelect(
          "SELECT COUNT(*) AS n FROM sync_events WHERE entity_type = 'store_profile'",
        ).getSingle();
        final pendingAfter = await database.customSelect(
          "SELECT COUNT(*) AS n FROM pending_sync_changes WHERE entity_type = 'store_profile'",
        ).getSingle();
        expect(durableAfter.read<String>('value'), durableBefore.read<String>('value'));
        expect(
          (syncAfter.data['n'] as num).toInt(),
          (syncBefore.data['n'] as num).toInt(),
        );
        expect(
          (pendingAfter.data['n'] as num).toInt(),
          (pendingBefore.data['n'] as num).toInt(),
        );
        expect(
          store.sync.changes.where((item) => item.entityType == 'store_profile'),
          hasLength(cachedSyncBefore),
        );
        await store.runtime.reloadAllAfterDatabaseChange();
        expect(
          store.runtime.profile.branches,
          const <OrganizationBranch>[
            OrganizationBranch(
              id: branchId,
              name: 'Audit Branch Before',
              code: 'AUD-BEFORE',
            ),
          ],
        );
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
