import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

// Evidence status: NOT_RUN. The first attempt splits cache and SQLite; a
// successful retry then converges the owner row and a fresh AppStore view.
void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-010-FA-02 successful retry after reset write failure converges cached and durable owner',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final ownerBefore = store.security.users.singleWhere(
        (user) => user.username == 'owner',
      );
      final durableBefore = (await BusinessSqliteStore.readUsers(database))
          .singleWhere((user) => user.id == ownerBefore.id);
      expect(durableBefore.passwordHash, ownerBefore.passwordHash);

      const trigger = 'audit_m02_w1_reject_reset_retry_user_write';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON app_users
        WHEN NEW.id = '${ownerBefore.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected support reset first write failure');
        END;
      ''');

      try {
        await expectLater(
          store.security.applySupportPasswordResetToLocalUser(
            username: ownerBefore.username,
            newPassword: 'SupportResetRetryRecovery456',
          ),
          throwsA(anything),
        );
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }

      final splitCache = store.security.users.singleWhere(
        (user) => user.id == ownerBefore.id,
      );
      final splitDurable = (await BusinessSqliteStore.readUsers(database))
          .singleWhere((user) => user.id == ownerBefore.id);
      expect(splitCache.passwordHash, isNot(ownerBefore.passwordHash));
      expect(splitDurable.passwordHash, durableBefore.passwordHash);

      expect(
        await store.security.applySupportPasswordResetToLocalUser(
          username: ownerBefore.username,
          newPassword: 'SupportResetRetryRecovery456',
        ),
        isTrue,
      );

      final cachedAfterRetry = store.security.users.singleWhere(
        (user) => user.id == ownerBefore.id,
      );
      final durableAfterRetry = (await BusinessSqliteStore.readUsers(database))
          .singleWhere((user) => user.id == ownerBefore.id);
      expect(cachedAfterRetry.passwordHash, isNot(durableBefore.passwordHash));
      expect(durableAfterRetry.passwordHash, cachedAfterRetry.passwordHash);
      expect(durableAfterRetry.updatedAt, cachedAfterRetry.updatedAt);
      expect(
        (await BusinessSqliteStore.readUsers(database))
            .where((user) => user.username == ownerBefore.username),
        hasLength(1),
      );

      await store.runtime.reloadAllAfterDatabaseChange();
      final reloadedOwner = store.security.users.singleWhere(
        (user) => user.id == ownerBefore.id,
      );
      expect(reloadedOwner.passwordHash, durableAfterRetry.passwordHash);
      expect(reloadedOwner.updatedAt, durableAfterRetry.updatedAt);
    },
  );
}
