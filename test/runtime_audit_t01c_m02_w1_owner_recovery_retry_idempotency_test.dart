import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-011-R-03 replaying owner identity recovery keeps one durable owner',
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
      expect(store.runtime.identity.storeId, storeId);
      expect(store.runtime.identity.branchId, branchId);
      expect(store.runtime.identity.syncMode, SyncMode.localOnly);
      expect(store.security.activeUser, isNull);
      expect(await store.security.login(username, password), isTrue);

      final matchingDurableOwners = (await BusinessSqliteStore.readUsers(
        SqliteMigrationManager.database!,
      ))
          .where((user) => user.username == 'replayed_owner')
          .toList();
      expect(matchingDurableOwners, hasLength(1));
      expect(matchingDurableOwners.single.id, firstOwner.id);
    },
  );
}
