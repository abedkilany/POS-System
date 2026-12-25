import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-013-FA-01 identity persistence failure compares app and owner state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final priorIdentity = store.runtime.identity;
      await database.customStatement('''
        CREATE TRIGGER w1_reject_registration_identity_persistence
        BEFORE INSERT ON settings
        WHEN NEW.key = 'app_identity_v1'
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 registration identity failure');
        END
      ''');
      addTearDown(() async {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w1_reject_registration_identity_persistence',
        );
      });

      await expectLater(
        store.security.recoverOnlineStoreOwnerIdentity(
          storeId: 'ST-REG-FAILURE01',
          branchId: 'BR-REG-FAILURE01',
          storeName: 'Registration Failure Shop',
          username: 'registration_failure_owner',
          password: 'RegistrationPass123',
          activateUser: false,
        ),
        throwsA(isNotNull),
      );

      expect(store.runtime.identity.storeId, 'ST-REG-FAILURE01');
      expect(store.runtime.identity.branchId, 'BR-REG-FAILURE01');
      final durableIdentity = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'app_identity_v1'",
      ).getSingle();
      expect(durableIdentity.read<String>('value'), isNotEmpty);
      expect(
        durableIdentity.read<String>('value'),
        isNot(contains('ST-REG-FAILURE01')),
      );
      expect(
        store.security.users.any(
          (user) => user.username == 'registration_failure_owner',
        ),
        isFalse,
      );
      final durableUsers = await BusinessSqliteStore.readUsers(database);
      expect(
        durableUsers.any(
          (user) => user.username == 'registration_failure_owner',
        ),
        isFalse,
      );
      expect(priorIdentity.storeId, isNot('ST-REG-FAILURE01'));
    },
  );
}
