import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-011-RI-01 replayed owner recovery keeps one durable identity and owner',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      const ownerName = 'recovery_retry_owner';
      const storeId = 'ST-RECOVERYRETRY01';
      const branchId = 'BR-RECOVERYRETRY01';

      Future<void> recover() => store.security.recoverOnlineStoreOwnerIdentity(
            storeId: storeId,
            branchId: branchId,
            storeName: 'Recovery Retry Shop',
            username: ownerName,
            password: 'RecoveryRetryPass123',
            deviceRole: DeviceRole.host,
            syncMode: SyncMode.localOnly,
            activateUser: false,
          );

      await recover();
      final firstOwner = store.security.users.singleWhere(
        (user) => user.username == ownerName,
      );
      await recover();

      final durableOwners = (await BusinessSqliteStore.readUsers(database))
          .where((user) => user.username == ownerName)
          .toList(growable: false);
      final durableIdentityRow = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('app_identity_v1'),
        ],
      ).getSingle();
      final durableIdentity = jsonDecode(
        durableIdentityRow.read<String>('value'),
      ) as Map<String, dynamic>;
      final durableActiveUserRow = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('active_user_v1'),
        ],
      ).getSingle();
      final durableProfileRow = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('store_profile_v5'),
        ],
      ).getSingle();
      final durableProfile = jsonDecode(
        durableProfileRow.read<String>('value'),
      ) as Map<String, dynamic>;

      expect(durableOwners, hasLength(1));
      expect(durableOwners.single.id, firstOwner.id);
      expect(durableOwners.single.roleId, 'admin');
      expect(durableOwners.single.passwordHash, store.security.users
          .singleWhere((user) => user.username == ownerName)
          .passwordHash);
      expect(durableIdentity['storeId'], storeId);
      expect(durableIdentity['branchId'], branchId);
      expect(durableActiveUserRow.read<String>('value'), isEmpty);
      expect(durableProfile['name'], 'Recovery Retry Shop');
      expect(store.runtime.identity.storeId, storeId);
      expect(store.runtime.identity.branchId, branchId);
      expect(store.security.activeUser, isNull);
      expect(
        await store.security.login(ownerName, 'RecoveryRetryPass123'),
        isTrue,
      );
      expect(store.security.activeUser?.id, firstOwner.id);
    },
  );
}
