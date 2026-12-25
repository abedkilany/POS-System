import 'package:drift/drift.dart' hide isNotNull;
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
    'AUD-T01C-M02-W2-SEC-001-FA-01 failed admin persistence leaves Host identity without an admin',
    () async {
      final store = await support.readyPhase5SqliteStore();
      await store.security.logout();
      await LocalDatabaseService.setString(BusinessSqliteStore.usersKey, '[]');
      await store.runtime.refreshAfterDatabaseChange(BusinessSqliteStore.usersKey);
      expect(store.security.users, isEmpty);
      final database = SqliteMigrationManager.database!;
      await database.customStatement('''
        CREATE TRIGGER w2_reject_initial_admin_write
        BEFORE INSERT ON app_users
        WHEN NEW.id LIKE 'admin_%'
        BEGIN
          SELECT RAISE(ABORT, 'injected initial administrator persistence failure');
        END
      ''');

      try {
        await expectLater(
          StoreBootstrapService.completeInitialAdminSetup(
            store,
            fullName: 'Failure Candidate Admin',
            username: 'failure_candidate_admin',
            password: 'FailureCandidatePass123',
          ),
          throwsA(anything),
        );

        expect(store.runtime.identity.deviceRole, DeviceRole.host);
        expect(store.security.users, isEmpty);
        expect(store.security.activeUser, isNull);
        final durableIdentity = await database.customSelect(
          "SELECT value FROM settings WHERE key = 'app_identity_v1'",
        ).getSingle();
        final identityJson = durableIdentity.read<String>('value');
        expect(identityJson, contains('"deviceRole":"host"'));
        expect(await BusinessSqliteStore.readUsers(database), isEmpty);
        final pendingAdminRows = await database.customSelect(
          "SELECT COUNT(*) AS n FROM app_users WHERE id LIKE 'admin_%'",
        ).getSingle();
        expect(pendingAdminRows.read<int>('n'), 0);
      } finally {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w2_reject_initial_admin_write',
        );
      }
    },
  );
}
