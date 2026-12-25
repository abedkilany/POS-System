import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'AUD-T01C-M02-W1-SEC-003-FA-01 logout active-user key failure compares memory and durable session',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final activeUserId = store.security.activeUser!.id;
      final durableBefore = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'active_user_v1'",
      ).getSingle();
      expect(durableBefore.read<String>('value'), activeUserId);
      await database.customStatement('''
        CREATE TRIGGER w1_reject_logout_active_user_key
        BEFORE INSERT ON settings
        WHEN NEW.key = 'active_user_v1' AND NEW.value = ''
        BEGIN
          SELECT RAISE(ABORT, 'injected M02-W1 logout persistence failure');
        END
      ''');
      addTearDown(() async {
        await database.customStatement(
          'DROP TRIGGER IF EXISTS w1_reject_logout_active_user_key',
        );
      });

      await expectLater(store.security.logout(), throwsA(isNotNull));

      expect(store.security.activeUser, isNull);
      final durableAfter = await database.customSelect(
        "SELECT value FROM settings WHERE key = 'active_user_v1'",
      ).getSingle();
      expect(durableAfter.read<String>('value'), activeUserId);
    },
  );
}
