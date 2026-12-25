import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-010-FA-01 failed support reset write splits cached and durable owner credentials',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final cachedBefore = store.security.users.singleWhere(
        (user) => user.username == 'owner',
      );
      final durableBefore = (await BusinessSqliteStore.readUsers(database))
          .singleWhere((user) => user.id == cachedBefore.id);
      expect(cachedBefore.passwordHash, durableBefore.passwordHash);
      await Future<void>.delayed(const Duration(milliseconds: 2));

      const trigger = 'audit_m02_w1_reject_support_reset_user_write';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON app_users
        WHEN NEW.id = '${cachedBefore.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected support reset user persistence failure');
        END;
      ''');

      try {
        await expectLater(
          store.security.applySupportPasswordResetToLocalUser(
            username: cachedBefore.username,
            newPassword: 'SupportResetAfterFailure456',
          ),
          throwsA(anything),
        );

        final cachedAfter = store.security.users.singleWhere(
          (user) => user.id == cachedBefore.id,
        );
        final durableAfter = (await BusinessSqliteStore.readUsers(database))
            .singleWhere((user) => user.id == cachedBefore.id);
        expect(cachedAfter.passwordHash, isNot(cachedBefore.passwordHash));
        expect(durableAfter.passwordHash, durableBefore.passwordHash);
        expect(cachedAfter.updatedAt.isAfter(cachedBefore.updatedAt), isTrue);
        expect(durableAfter.updatedAt, durableBefore.updatedAt);
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }

      await store.runtime.reloadAllAfterDatabaseChange();
      final reloadedOwner = store.security.users.singleWhere(
        (user) => user.id == cachedBefore.id,
      );
      expect(reloadedOwner.passwordHash, durableBefore.passwordHash);
      expect(reloadedOwner.updatedAt, durableBefore.updatedAt);
    },
  );
}
