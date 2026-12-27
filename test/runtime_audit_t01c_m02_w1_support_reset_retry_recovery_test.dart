import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

// Evidence status: NOT_RUN. A rejected local user write must preserve both
// the cached account and its durable value before a later successful retry.
void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-010 reset write failure preserves cache and durable user before retry',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final ownerBefore = store.security.users.singleWhere(
        (user) => user.username == 'owner',
      );
      final durableBefore = (await BusinessSqliteStore.readUsers(database))
          .singleWhere((user) => user.id == ownerBefore.id);
      final settingsBefore = (await database.customSelect(
        "SELECT value FROM settings WHERE key = 'users_v1'",
      ).getSingle()).data['value'];
      final mirrorBefore = (await database.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'users_v1'",
      ).getSingle()).data['value'];
      expect(durableBefore.passwordHash, ownerBefore.passwordHash);

      const trigger = 'audit_m02_w1_reject_reset_retry_user_write';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON app_users
        WHEN NEW.id = '${ownerBefore.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected support reset user write failure');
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

      final cacheAfterFailure = store.security.users.singleWhere(
        (user) => user.id == ownerBefore.id,
      );
      final durableAfterFailure = (await BusinessSqliteStore.readUsers(database))
          .singleWhere((user) => user.id == ownerBefore.id);
      expect(cacheAfterFailure.passwordHash, ownerBefore.passwordHash);
      expect(cacheAfterFailure.updatedAt, ownerBefore.updatedAt);
      expect(durableAfterFailure.passwordHash, durableBefore.passwordHash);
      expect(durableAfterFailure.updatedAt, durableBefore.updatedAt);
      expect((await database.customSelect(
        "SELECT value FROM settings WHERE key = 'users_v1'",
      ).getSingle()).data['value'], settingsBefore);
      expect((await database.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'users_v1'",
      ).getSingle()).data['value'], mirrorBefore);
      expect(LocalDatabaseService.getString('users_v1'), settingsBefore);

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
      final settingsAfterRetry = (await database.customSelect(
        "SELECT value FROM settings WHERE key = 'users_v1'",
      ).getSingle()).data['value'] as String;
      final mirrorAfterRetry = (await database.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'users_v1'",
      ).getSingle()).data['value'];
      expect(mirrorAfterRetry, settingsAfterRetry);
      expect(
        (jsonDecode(settingsAfterRetry) as List)
            .where((user) => (user as Map)['id'] == ownerBefore.id),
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
