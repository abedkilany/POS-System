import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R12-A03-W2-SEC-003-FAILURE failed logout persistence keeps '
    'visible and durable session preimages',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      try {
        expect(
          await store.security.login('owner', 'OwnerPass123', remember: true),
          isTrue,
        );
        final activeUserBefore = store.security.activeUser;
        final rememberedBefore = store.security.rememberLogin;
        final activeIdBefore =
            LocalDatabaseService.getString('active_user_v1');
        final rememberedValueBefore =
            LocalDatabaseService.getString('remember_login_v1');
        expect(activeUserBefore, isNotNull);
        expect(rememberedBefore, isTrue);
        expect(activeIdBefore, activeUserBefore!.id);
        expect(rememberedValueBefore, 'true');

        await database.customStatement('''
          CREATE TEMP TRIGGER r12_a03_w2_reject_logout_marker
          BEFORE INSERT ON settings
          WHEN NEW.key = 'remember_login_v1'
          BEGIN
            SELECT RAISE(ABORT, 'injected R12 A03 W2 logout persistence failure');
          END
        ''');
        try {
          await expectLater(
            store.security.logout(),
            throwsA(
              predicate<Object>(
                (error) => error
                    .toString()
                    .contains('injected R12 A03 W2 logout persistence failure'),
              ),
            ),
          );
        } finally {
          await database.customStatement(
            'DROP TRIGGER IF EXISTS r12_a03_w2_reject_logout_marker',
          );
        }

        expect(store.security.activeUser, activeUserBefore);
        expect(store.security.rememberLogin, rememberedBefore);
        expect(LocalDatabaseService.getString('active_user_v1'), activeIdBefore);
        expect(
          LocalDatabaseService.getString('remember_login_v1'),
          rememberedValueBefore,
        );
      } finally {
        await support.shutdownPhase5SqliteStoreForTesting();
      }
    },
  );
}
