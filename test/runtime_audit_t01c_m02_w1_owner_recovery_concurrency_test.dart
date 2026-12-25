import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-011-C-01 overlapping recovery calls retain one local owner',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await Future.wait(<Future<void>>[
        store.security.recoverOnlineStoreOwnerIdentity(
          storeId: 'ST-RECOVERY-RACE01',
          branchId: 'BR-RECOVERY-RACE01',
          storeName: 'Concurrent Recovery Shop',
          username: 'concurrent_recovery_owner',
          password: 'ConcurrentOwnerPass123',
          activateUser: false,
        ),
        store.security.recoverOnlineStoreOwnerIdentity(
          storeId: 'ST-RECOVERY-RACE01',
          branchId: 'BR-RECOVERY-RACE01',
          storeName: 'Concurrent Recovery Shop',
          username: 'concurrent_recovery_owner',
          password: 'ConcurrentOwnerPass123',
          activateUser: false,
        ),
      ]);

      final memoryOwners = store.security.users
          .where((user) => user.username == 'concurrent_recovery_owner')
          .toList();
      expect(memoryOwners, hasLength(1));
      expect(store.runtime.identity.storeId, 'ST-RECOVERY-RACE01');
      expect(store.runtime.identity.branchId, 'BR-RECOVERY-RACE01');
      final durableOwners = await BusinessSqliteStore.readUsers(
        SqliteMigrationManager.database!,
      );
      final matchingOwners = durableOwners
          .where((user) => user.username == 'concurrent_recovery_owner')
          .toList();
      expect(matchingOwners, hasLength(1));
      expect(matchingOwners.single.id, memoryOwners.single.id);
      expect(store.security.activeUser, isNull);
    },
  );
}
