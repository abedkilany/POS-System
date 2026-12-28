import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/store_bootstrap_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R12-A03-W2-SEC-011-FAILURE failed local owner recovery write '
    'preserves identity, profile, role, user, and session preimages',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      try {
        final identityBefore = store.runtime.identity;
        final durableIdentityBefore =
            LocalDatabaseService.getString('app_identity_v1');
        final profileBefore = store.runtime.profile;
        final durableRolesBefore =
            await BusinessSqliteStore.readRoles(database);
        final visibleUsersBefore = store.security.users.toList(growable: false);
        final durableUsersBefore =
            await BusinessSqliteStore.readUsers(database);
        final activeUserBefore = store.security.activeUser;
        final rememberLoginBefore = store.security.rememberLogin;

        await database.customStatement('''
          CREATE TEMP TRIGGER r12_a03_w2_reject_owner_recovery_write
          BEFORE INSERT ON app_users
          WHEN NEW.username = 'r12_a03_w2_owner'
          BEGIN
            SELECT RAISE(ABORT, 'injected R12 A03 W2 owner-recovery failure');
          END
        ''');
        try {
          await expectLater(
            StoreBootstrapService.recoverOnlineStoreOwnerIdentity(
              store,
              storeId: 'ST-R12A03W2',
              branchId: 'BR-R12A03W2',
              storeName: 'Recovered R12 A03 W2',
              username: 'r12_a03_w2_owner',
              password: 'R12A03W2OwnerPass123',
              hostDeviceId: store.sync.deviceId,
              deviceRole: DeviceRole.host,
              syncMode: SyncMode.localOnly,
            ),
            throwsA(
              predicate<Object>(
                (error) => error
                    .toString()
                    .contains('injected R12 A03 W2 owner-recovery failure'),
              ),
            ),
          );
        } finally {
          await database.customStatement(
            'DROP TRIGGER IF EXISTS r12_a03_w2_reject_owner_recovery_write',
          );
        }

        expect(store.runtime.identity, identityBefore);
        expect(
          LocalDatabaseService.getString('app_identity_v1'),
          durableIdentityBefore,
        );
        expect(store.runtime.profile, profileBefore);
        expect(await BusinessSqliteStore.readRoles(database), durableRolesBefore);
        expect(store.security.users, visibleUsersBefore);
        expect(await BusinessSqliteStore.readUsers(database), durableUsersBefore);
        expect(store.security.activeUser, activeUserBefore);
        expect(store.security.rememberLogin, rememberLoginBefore);
      } finally {
        await support.shutdownPhase5SqliteStoreForTesting();
      }
    },
  );
}
