import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'R17-A03-W2 SEC-010 remote reset success and local write failure preserve local preimage',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final ownerBefore = store.security.users.singleWhere(
        (user) => user.username == 'owner',
      );
      final durableBefore = (await BusinessSqliteStore.readUsers(database))
          .singleWhere((user) => user.id == ownerBefore.id);
      expect(durableBefore.passwordHash, ownerBefore.passwordHash);

      var remoteResetRequests = 0;
      final authService = AccountAuthService(
        client: MockClient((request) async {
          remoteResetRequests += 1;
          expect(request.method, 'POST');
          expect(request.url.path, endsWith('/api/auth/password-reset'));
          return http.Response(
            jsonEncode(<String, dynamic>{'ok': true, 'message': 'reset'}),
            200,
            headers: const <String, String>{
              'content-type': 'application/json',
            },
          );
        }),
      );
      final remoteResult = await authService.confirmSupportPasswordReset(
        loginName: 'owner@phase5-store',
        resetCode: 'AUDIT-RESET-CODE',
        newPassword: 'R17LocalFailureReset456',
      );
      expect(remoteResult.ok, isTrue);
      expect(remoteResetRequests, 1);

      const trigger = 'r17_a03_w2_reject_support_reset_user_write';
      await database.customStatement('''
        CREATE TRIGGER $trigger
        BEFORE INSERT ON app_users
        WHEN NEW.id = '${ownerBefore.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected local support reset write failure');
        END;
      ''');

      try {
        await expectLater(
          store.security.applySupportPasswordResetToLocalUser(
            username: ownerBefore.username,
            newPassword: 'R17LocalFailureReset456',
          ),
          throwsA(predicate<Object>(
            (error) => error
                .toString()
                .contains('injected local support reset write failure'),
          )),
        );
      } finally {
        await database.customStatement('DROP TRIGGER IF EXISTS $trigger');
      }

      final ownerAfterFailure = store.security.users.singleWhere(
        (user) => user.id == ownerBefore.id,
      );
      final durableAfterFailure =
          (await BusinessSqliteStore.readUsers(database)).singleWhere(
        (user) => user.id == ownerBefore.id,
      );
      expect(remoteResetRequests, 1);
      expect(ownerAfterFailure.passwordHash, ownerBefore.passwordHash);
      expect(ownerAfterFailure.updatedAt, ownerBefore.updatedAt);
      expect(durableAfterFailure.passwordHash, durableBefore.passwordHash);
      expect(durableAfterFailure.updatedAt, durableBefore.updatedAt);

      await store.runtime.reloadAllAfterDatabaseChange();
      final ownerAfterReload = store.security.users.singleWhere(
        (user) => user.id == ownerBefore.id,
      );
      expect(ownerAfterReload.passwordHash, durableBefore.passwordHash);
      expect(ownerAfterReload.updatedAt, durableBefore.updatedAt);
    },
  );
}
