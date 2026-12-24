import 'dart:convert';

import 'package:drift/drift.dart' hide isNotNull;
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
    'M02-W1 support reset applies remote confirmation to local SQLite owner',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      Map<String, dynamic>? remoteRequest;
      final service = AccountAuthService(
        client: MockClient((request) async {
          expect(request.method, 'POST');
          expect(request.url.path, '/api/auth/password-reset');
          remoteRequest =
              jsonDecode(request.body) as Map<String, dynamic>;
          return http.Response(
            jsonEncode(<String, dynamic>{'ok': true, 'message': 'reset'}),
            200,
            headers: const <String, String>{'content-type': 'application/json'},
          );
        }),
      );

      final remoteResult = await service.confirmSupportPasswordReset(
        loginName: ' OWNER@phase5-store ',
        resetCode: ' audit-reset-code ',
        newPassword: 'NewOwnerPass123',
      );
      expect(remoteResult.ok, isTrue);
      expect(remoteRequest, <String, dynamic>{
        'loginName': 'owner@phase5-store',
        'resetCode': 'AUDIT-RESET-CODE',
        'newPassword': 'NewOwnerPass123',
      });

      final applied = await store.security.applySupportPasswordResetToLocalUser(
        username: 'owner',
        newPassword: 'NewOwnerPass123',
      );
      expect(applied, isTrue);
      await store.security.logout();
      expect(await store.security.login('owner', 'OwnerPass123'), isFalse);
      expect(await store.security.login('owner', 'NewOwnerPass123'), isTrue);

      final persistedUsers = await BusinessSqliteStore.readUsers(database);
      final persistedOwner =
          persistedUsers.singleWhere((user) => user.username == 'owner');
      expect(persistedOwner.passwordHash, isNot('NewOwnerPass123'));
      expect(
        persistedOwner.passwordHash,
        store.security.storeOwnerUser!.passwordHash,
      );
    },
  );
}
