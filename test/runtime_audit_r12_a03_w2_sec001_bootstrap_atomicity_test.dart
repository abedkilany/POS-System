import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/store_bootstrap_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/data/app_store.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-R12-A03-W2-SEC-001-FAILURE bootstrap persistence failure '
    'restores durable and visible preimages',
    () async {
      SharedPreferences.setMockInitialValues(const <String, Object>{});
      const secureStorageChannel =
          MethodChannel('plugins.it_nomads.com/flutter_secure_storage');
      final secureStorage = <String, String>{};
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(secureStorageChannel, (call) async {
        switch (call.method) {
          case 'read':
            return secureStorage[call.arguments['key'] as String];
          case 'write':
            secureStorage[call.arguments['key'] as String] =
                call.arguments['value'] as String? ?? '';
            return null;
          case 'delete':
            secureStorage.remove(call.arguments['key'] as String);
            return null;
          case 'containsKey':
            return secureStorage.containsKey(call.arguments['key'] as String);
          case 'readAll':
            return secureStorage;
          case 'deleteAll':
            secureStorage.clear();
            return null;
          default:
            return null;
        }
      });

      LocalDatabaseService.clearInMemoryStoreForTesting();
      await LocalDatabaseService.resetForTesting();
      await SqliteMigrationManager.initializeFreshSqlite();
      final database = SqliteMigrationManager.database!;
      await LocalDatabaseService.useSqliteDatabaseForTesting(database);
      await LocalDatabaseService.initialize();
      await database.initializeFoundation();

      final store = AppStore();
      try {
        await store.runtime.initialize();
        final identityBefore = store.runtime.identity;
        final durableIdentityBefore =
            LocalDatabaseService.getString('app_identity_v1');
        final usersBefore = await BusinessSqliteStore.readUsers(database);
        final activeUserBefore = store.security.activeUser;

        await database.customStatement('''
          CREATE TEMP TRIGGER r12_a03_w2_reject_bootstrap_user
          BEFORE INSERT ON app_users
          WHEN NEW.username = 'r12_a03_w2_admin'
          BEGIN
            SELECT RAISE(ABORT, 'injected R12 A03 W2 bootstrap failure');
          END
        ''');
        try {
          await expectLater(
            StoreBootstrapService.completeInitialAdminSetup(
              store,
              fullName: 'R12 A03 W2 Admin',
              username: 'r12_a03_w2_admin',
              password: 'R12A03W2Pass123',
            ),
            throwsA(
              predicate<Object>(
                (error) => error
                    .toString()
                    .contains('injected R12 A03 W2 bootstrap failure'),
              ),
            ),
          );
        } finally {
          await database.customStatement(
            'DROP TRIGGER IF EXISTS r12_a03_w2_reject_bootstrap_user',
          );
        }

        expect(store.runtime.identity, identityBefore);
        expect(LocalDatabaseService.getString('app_identity_v1'),
            durableIdentityBefore);
        expect(store.security.users, isEmpty);
        expect(await BusinessSqliteStore.readUsers(database), usersBefore);
        expect(store.security.activeUser, activeUserBefore);
        expect(activeUserBefore, isNull);

        // Keep a direct decode witness so this checks the durable identity's
        // semantic preimage as well as its exact stored JSON representation.
        expect(
          jsonDecode(LocalDatabaseService.getString('app_identity_v1')!),
          identityBefore.toJson(),
        );
      } finally {
        await store.runtime.prepareForShutdown();
        store.dispose();
        await LocalDatabaseService.flushPendingWrites();
        await LocalDatabaseService.resetForTesting();
      }
    },
  );
}
