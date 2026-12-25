import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-011-R-02 recovered owner and identity survive SQLite reopen',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.recoverOnlineStoreOwnerIdentity(
        storeId: 'ST-RECOVERY-RESTART01',
        branchId: 'BR-RECOVERY-RESTART01',
        storeName: 'Recovered Restart Shop',
        username: 'recovered_owner',
        password: 'RecoveredPass123',
        activateUser: false,
      );
      expect(store.runtime.identity.storeId, 'ST-RECOVERY-RESTART01');
      expect(store.runtime.identity.branchId, 'BR-RECOVERY-RESTART01');
      expect(store.runtime.identity.syncMode, SyncMode.localOnly);
      expect(store.security.activeUser, isNull);
      expect(await store.security.login('recovered_owner', 'RecoveredPass123'),
          isTrue);
      await store.security.logout();

      await support.shutdownPhase5SqliteStoreForTesting();
      final reopenedStatus =
          await SqliteMigrationManager.initializeFromExistingSqliteIfValidated();
      expect(reopenedStatus.sqliteFoundationReady, isTrue);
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

      expect(restarted.runtime.identity.storeId, 'ST-RECOVERY-RESTART01');
      expect(restarted.runtime.identity.branchId, 'BR-RECOVERY-RESTART01');
      expect(restarted.runtime.identity.syncMode, SyncMode.localOnly);
      expect(restarted.security.activeUser, isNull);
      expect(restarted.security.hasLocalAdminUser, isTrue);
      expect(
        await restarted.security.login('recovered_owner', 'RecoveredPass123'),
        isTrue,
      );
    },
  );
}
