import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R12-A03-W2-SEC-010-FAILURE failed local support-reset write '
    'preserves visible and durable user preimages',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      try {
        final ownerBefore = store.security.users
            .singleWhere((user) => user.username == 'owner');
        final activeUserBefore = store.security.activeUser;
        final durableOwnerBefore = (await BusinessSqliteStore.readUsers(database))
            .singleWhere((user) => user.id == ownerBefore.id);

        await database.customStatement('''
          CREATE TEMP TRIGGER r12_a03_w2_reject_support_reset_write
          BEFORE INSERT ON app_users
          WHEN NEW.id = '${ownerBefore.id}'
          BEGIN
            SELECT RAISE(ABORT, 'injected R12 A03 W2 support-reset failure');
          END
        ''');
        try {
          await expectLater(
            store.security.applySupportPasswordResetToLocalUser(
              username: 'owner',
              newPassword: 'R12A03W2ResetPass123',
            ),
            throwsA(
              predicate<Object>(
                (error) => error
                    .toString()
                    .contains('injected R12 A03 W2 support-reset failure'),
              ),
            ),
          );
        } finally {
          await database.customStatement(
            'DROP TRIGGER IF EXISTS r12_a03_w2_reject_support_reset_write',
          );
        }

        expect(
          store.security.users.singleWhere((user) => user.id == ownerBefore.id),
          ownerBefore,
        );
        expect(store.security.activeUser, activeUserBefore);
        expect(
          (await BusinessSqliteStore.readUsers(database))
              .singleWhere((user) => user.id == ownerBefore.id),
          durableOwnerBefore,
        );
      } finally {
        await support.shutdownPhase5SqliteStoreForTesting();
      }
    },
  );
}
