import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-011-R-03 replay keeps one owner but rewrites credential state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      const storeId = 'ST-RECOVERY-REPLAY03';
      const branchId = 'BR-RECOVERY-REPLAY03';
      const storeName = 'Recovered Replay Shop';
      const username = 'replayed_owner';
      const password = 'RecoveredReplayPass123';

      await store.security.recoverOnlineStoreOwnerIdentity(
        storeId: storeId,
        branchId: branchId,
        storeName: storeName,
        username: username,
        password: password,
        activateUser: false,
      );
      final firstOwner = store.security.users
          .singleWhere((user) => user.username == 'replayed_owner');
      final database = SqliteMigrationManager.database!;
      final firstIdentity = store.runtime.identity;
      final firstIdentitySettingsRow = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'app_identity_v1'",
      ).getSingle();
      final firstIdentityMirrorRow = await database.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
      ).getSingle();
      expect(
        firstIdentityMirrorRow.read<String>('value'),
        firstIdentitySettingsRow.read<String>('value'),
      );
      final firstProfile = LocalDatabaseService.getString('store_profile_v5');
      final firstSyncChanges = store.sync.changes.length;
      final firstPendingSyncCount = (await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      ).get())
          .single
          .read<int>('row_count');
      final firstDurableOwner = (await BusinessSqliteStore.readUsers(database))
          .singleWhere((user) => user.username == username);

      await Future<void>.delayed(const Duration(milliseconds: 2));

      await store.security.recoverOnlineStoreOwnerIdentity(
        storeId: storeId,
        branchId: branchId,
        storeName: storeName,
        username: username,
        password: password,
        activateUser: false,
      );

      final matchingMemoryOwners = store.security.users
          .where((user) => user.username == 'replayed_owner')
          .toList();
      expect(matchingMemoryOwners, hasLength(1));
      expect(matchingMemoryOwners.single.id, firstOwner.id);
      expect(
        matchingMemoryOwners.single.passwordHash,
        isNot(firstOwner.passwordHash),
      );
      expect(matchingMemoryOwners.single.updatedAt.isAfter(firstOwner.updatedAt),
          isTrue);
      expect(store.runtime.identity.storeId, storeId);
      expect(store.runtime.identity.branchId, branchId);
      expect(store.runtime.identity.updatedAt.isAfter(firstIdentity.updatedAt),
          isTrue);
      final secondIdentitySettingsRow = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'app_identity_v1'",
      ).getSingle();
      final secondIdentityMirrorRow = await database.customSelect(
        "SELECT value FROM local_key_values WHERE key = 'app_identity_v1'",
      ).getSingle();
      final secondIdentitySettings = jsonDecode(
        secondIdentitySettingsRow.read<String>('value'),
      ) as Map<String, dynamic>;
      expect(
        secondIdentityMirrorRow.read<String>('value'),
        secondIdentitySettingsRow.read<String>('value'),
      );
      expect(secondIdentitySettings['storeId'], storeId);
      expect(secondIdentitySettings['branchId'], branchId);
      expect(
        secondIdentitySettings['updatedAt'],
        store.runtime.identity.updatedAt.toIso8601String(),
      );
      expect(store.runtime.identity.syncMode, SyncMode.localOnly);
      expect(store.security.activeUser, isNull);
      expect(store.runtime.profile.name, storeName);
      expect(LocalDatabaseService.getString('active_user_v1'), isEmpty);
      expect(await store.security.login(username, password), isTrue);

      final matchingDurableOwners = (await BusinessSqliteStore.readUsers(
        database,
      ))
          .where((user) => user.username == 'replayed_owner')
          .toList();
      expect(matchingDurableOwners, hasLength(1));
      expect(matchingDurableOwners.single.id, firstOwner.id);
      expect(matchingDurableOwners.single.passwordHash,
          isNot(firstDurableOwner.passwordHash));
      expect(LocalDatabaseService.getString('store_profile_v5'), firstProfile);
      expect(store.sync.changes, hasLength(firstSyncChanges));
      final secondPendingSyncCount = (await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      ).get())
          .single
          .read<int>('row_count');
      expect(secondPendingSyncCount, firstPendingSyncCount);
    },
  );
}
