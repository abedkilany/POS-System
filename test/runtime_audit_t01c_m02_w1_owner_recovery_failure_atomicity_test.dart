import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-011-FA-01 identity write failure leaves recovered cache ahead of durable identity',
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
