import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-011-FA-01 owner persistence failure leaves recovered identity without durable owner',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final initialStoreId = store.runtime.identity.storeId;
      final initialStoredProfile =
          LocalDatabaseService.getString('store_profile_v5');
      final initialSyncEventCount = store.sync.changes.length;
      final initialPendingSyncCount = (await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      ).getSingle())
          .read<int>('row_count');
      await database.customStatement('''
        CREATE TRIGGER w1_reject_recovered_owner_insert
        BEFORE INSERT ON app_users
        WHEN NEW.username = 'atomicity_owner'
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 recovery owner failure');
        END
      ''');
      addTearDown(() async {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w1_reject_recovered_owner_insert',
        );
      });

      await expectLater(
        store.security.recoverOnlineStoreOwnerIdentity(
          storeId: 'ST-RECOVERY-ATOMICITY01',
          branchId: 'BR-RECOVERY-ATOMICITY01',
          storeName: 'Recovery Atomicity Shop',
          username: 'atomicity_owner',
          password: 'AtomicityOwnerPass123',
          activateUser: false,
        ),
        throwsA(isNotNull),
      );

      await database.customStatement(
        'DROP TRIGGER IF EXISTS w1_reject_recovered_owner_insert',
      );
      expect(store.runtime.identity.storeId, 'ST-RECOVERY-ATOMICITY01');
      expect(store.runtime.identity.branchId, 'BR-RECOVERY-ATOMICITY01');
      expect(initialStoreId, isNot('ST-RECOVERY-ATOMICITY01'));
      expect(store.runtime.profile.name, 'Recovery Atomicity Shop');
      expect(
        LocalDatabaseService.getString('store_profile_v5'),
        initialStoredProfile,
      );
      final durableIdentity = AppIdentity.fromJson(
        Map<String, dynamic>.from(
          jsonDecode(LocalDatabaseService.getString('app_identity_v1')!) as Map,
        ),
      );
      expect(durableIdentity.storeId, 'ST-RECOVERY-ATOMICITY01');
      final durableActiveUser = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'active_user_v1'",
      ).getSingle();
      expect(durableActiveUser.read<String>('value'), isEmpty);
      final inMemoryOwners = store.security.users
          .where((user) => user.username == 'atomicity_owner')
          .toList();
      expect(inMemoryOwners, hasLength(1));
      final durableOwners = await BusinessSqliteStore.readUsers(database);
      expect(
        durableOwners.where((user) => user.username == 'atomicity_owner'),
        isEmpty,
      );
      expect(store.security.activeUser, isNull);
      expect(store.sync.changes, hasLength(initialSyncEventCount));
      final pendingSyncRows = await database.customSelect(
        'SELECT COUNT(*) AS row_count FROM pending_sync_changes',
      ).getSingle();
      expect(pendingSyncRows.read<int>('row_count'), initialPendingSyncCount);
    },
  );

  test(
    'AUD-T01C-M02-W1-SEC-011-FA-02 identity write failure leaves recovered cache ahead of durable identity',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final priorProfileName = store.runtime.profile.name;
      final durableIdentityBefore = await database.customSelect(
        'SELECT value FROM settings WHERE key = ?',
        variables: const <Variable<Object>>[
          Variable<String>('app_identity_v1'),
        ],
      ).getSingle();
      final priorIdentity = jsonDecode(
        durableIdentityBefore.read<String>('value'),
      ) as Map<String, dynamic>;
      const trigger = 'audit_m02_w1_reject_owner_recovery_identity_write';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON settings
        WHEN NEW.key = 'app_identity_v1'
        BEGIN
          SELECT RAISE(ABORT, 'injected owner recovery identity write failure');
        END;
      ''');

      try {
        await expectLater(
          store.security.recoverOnlineStoreOwnerIdentity(
            storeId: 'ST-RECOVERYFAIL01',
            branchId: 'BR-RECOVERYFAIL01',
            storeName: 'Recovery Failure Shop',
            username: 'owner',
            password: 'RecoveryFailurePass123',
            activateUser: false,
          ),
          throwsA(anything),
        );

        final durableIdentityAfter = await database.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: const <Variable<Object>>[
            Variable<String>('app_identity_v1'),
          ],
        ).getSingle();
        final persistedIdentity = jsonDecode(
          durableIdentityAfter.read<String>('value'),
        ) as Map<String, dynamic>;
        final durableProfile = await database.customSelect(
          'SELECT value FROM settings WHERE key = ?',
          variables: const <Variable<Object>>[
            Variable<String>('store_profile_v5'),
          ],
        ).getSingle();
        final persistedProfile = jsonDecode(
          durableProfile.read<String>('value'),
        ) as Map<String, dynamic>;

        expect(store.runtime.identity.storeId, 'ST-RECOVERYFAIL01');
        expect(store.runtime.identity.branchId, 'BR-RECOVERYFAIL01');
        expect(persistedIdentity['storeId'], priorIdentity['storeId']);
        expect(persistedIdentity['branchId'], priorIdentity['branchId']);
        expect(store.runtime.profile.name, priorProfileName);
        expect(persistedProfile['name'], priorProfileName);
        expect(
          store.security.users.where((user) => user.username == 'owner'),
          hasLength(1),
        );
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }
    },
  );
}
