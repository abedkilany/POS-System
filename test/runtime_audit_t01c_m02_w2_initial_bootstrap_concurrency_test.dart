import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/store_bootstrap_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_identity.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W2-SEC-001-N-01 initial setup creates the durable Host owner',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await LocalDatabaseService.setString(BusinessSqliteStore.usersKey, '[]');
      await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.usersKey);
      expect(store.security.users, isEmpty);

      await StoreBootstrapService.completeInitialAdminSetup(
        store,
        fullName: 'W2 Initial Setup Owner',
        username: 'w2_initial_setup_owner',
        password: 'W2InitialSetupPass123',
        requestId: 'w2-initial-setup-normal-001',
      );

      final durableUsers = await BusinessSqliteStore.readUsers(
        SqliteMigrationManager.database!,
      );
      final owner = durableUsers.single;
      final durableIdentity = await SqliteMigrationManager.database!
          .customSelect(
        "SELECT value FROM settings WHERE key = 'app_identity_v1'",
      ).getSingle();
      expect(owner.username, 'w2_initial_setup_owner');
      expect(owner.fullName, 'W2 Initial Setup Owner');
      expect(owner.passwordHash, isNot('W2InitialSetupPass123'));
      expect(store.security.activeUser?.id, owner.id);
      expect(store.runtime.identity.deviceRole, DeviceRole.host);
      expect(
        durableIdentity.read<String>('value'),
        contains('"deviceRole":"host"'),
      );
    },
  );

  test(
    'AUD-T01C-M02-W2-SEC-001-C-01 overlapping initial admin setup has one durable winner',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await LocalDatabaseService.setString(BusinessSqliteStore.usersKey, '[]');
      await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.usersKey);
      expect(store.security.users, isEmpty);

      Future<bool> attempt({
        required String fullName,
        required String username,
        required String password,
        required String requestId,
      }) async {
        try {
          await StoreBootstrapService.completeInitialAdminSetup(
            store,
            fullName: fullName,
            username: username,
            password: password,
            requestId: requestId,
          );
          return true;
        } on StateError {
          return false;
        }
      }

      final outcomes = await Future.wait(<Future<bool>>[
        attempt(
          fullName: 'First Concurrent Admin',
          username: 'first_concurrent_admin',
          password: 'FirstConcurrentPass123',
          requestId: 'w2-initial-setup-concurrent-first-001',
        ),
        attempt(
          fullName: 'Second Concurrent Admin',
          username: 'second_concurrent_admin',
          password: 'SecondConcurrentPass123',
          requestId: 'w2-initial-setup-concurrent-second-002',
        ),
      ]);
      final durableUsers = await BusinessSqliteStore.readUsers(
        SqliteMigrationManager.database!,
      );
      final setupReceipts = await SqliteMigrationManager.database!.customSelect(
        "SELECT value FROM settings "
        "WHERE key LIKE 'initial_admin_setup_receipt_v1_%'",
      ).get();

      expect(outcomes.where((accepted) => accepted), hasLength(1));
      expect(durableUsers, hasLength(1));
      expect(store.security.users, hasLength(1));
      expect(store.security.users.single.username, durableUsers.single.username);
      expect(store.security.activeUser?.id, durableUsers.single.id);
      expect(store.runtime.identity.deviceRole, DeviceRole.host);
      expect(setupReceipts, hasLength(1));
      final receipt =
          jsonDecode(setupReceipts.single.read<String>('value')) as Map;
      expect(receipt['userId'], durableUsers.single.id);
      expect(receipt['username'], durableUsers.single.username);
      expect(receipt['fullName'], durableUsers.single.fullName);
    },
  );
}
