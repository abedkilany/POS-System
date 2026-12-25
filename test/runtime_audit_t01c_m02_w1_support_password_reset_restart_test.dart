import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-010-R-01 support reset credential survives SQLite and AppStore restart',
    () async {
      final store = await support.readyPhase5SqliteStore();
      expect(
        await store.security.applySupportPasswordResetToLocalUser(
          username: 'owner',
          newPassword: 'RestartedOwnerPass123',
        ),
        isTrue,
      );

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

      expect(await restarted.security.login('owner', 'OwnerPass123'), isFalse);
      expect(
        await restarted.security.login('owner', 'RestartedOwnerPass123'),
        isTrue,
      );
      final persistedOwner = (await BusinessSqliteStore.readUsers(
        SqliteMigrationManager.database!,
      )).singleWhere((user) => user.username == 'owner');
      expect(persistedOwner.passwordHash, isNot('RestartedOwnerPass123'));
      await restarted.security.logout();
      expect(await restarted.security.login('owner', 'OwnerPass123'), isFalse);
      expect(
        await restarted.security.login('owner', 'RestartedOwnerPass123'),
        isTrue,
      );
    },
  );
}
