import 'dart:async';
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
    'AUD-T01C-M02-W1-SEC-010-RI-01 identical support reset requests rewrite local credential state',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final requestBodies = <Map<String, dynamic>>[];
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/auth/password-reset');
        requestBodies.add(jsonDecode(request.body) as Map<String, dynamic>);
        return http.Response(
          jsonEncode(<String, dynamic>{'ok': true, 'message': 'reset'}),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      });
      addTearDown(client.close);

      await http.runWithClient(() async {
        final firstResult =
            await AccountAuthService().confirmSupportPasswordReset(
          loginName: 'OWNER@phase5-store',
          resetCode: 'audit-reset-replay',
          newPassword: 'ResetReplayPass456',
        );
        expect(firstResult.ok, isTrue);
        expect(
          await store.security.applySupportPasswordResetToLocalUser(
            username: 'owner',
            newPassword: 'ResetReplayPass456',
          ),
          isTrue,
        );
        final firstOwner = store.security.users.singleWhere(
          (user) => user.username == 'owner',
        );

        await Future<void>.delayed(const Duration(milliseconds: 2));
        final secondResult =
            await AccountAuthService().confirmSupportPasswordReset(
          loginName: 'OWNER@phase5-store',
          resetCode: 'audit-reset-replay',
          newPassword: 'ResetReplayPass456',
        );
        expect(secondResult.ok, isTrue);
        expect(
          await store.security.applySupportPasswordResetToLocalUser(
            username: 'owner',
            newPassword: 'ResetReplayPass456',
          ),
          isTrue,
        );

        expect(requestBodies, <Map<String, dynamic>>[
          <String, dynamic>{
            'loginName': 'owner@phase5-store',
            'resetCode': 'AUDIT-RESET-REPLAY',
            'newPassword': 'ResetReplayPass456',
          },
          <String, dynamic>{
            'loginName': 'owner@phase5-store',
            'resetCode': 'AUDIT-RESET-REPLAY',
            'newPassword': 'ResetReplayPass456',
          },
        ]);
        final matchingOwners = store.security.users
            .where((user) => user.username == 'owner')
            .toList();
        expect(matchingOwners, hasLength(1));
        expect(matchingOwners.single.id, firstOwner.id);
        expect(
          matchingOwners.single.passwordHash,
          isNot(firstOwner.passwordHash),
        );
        expect(
          matchingOwners.single.updatedAt.isAfter(firstOwner.updatedAt),
          isTrue,
        );

        final durableOwners = (await BusinessSqliteStore.readUsers(database))
            .where((user) => user.username == 'owner')
            .toList();
        expect(durableOwners, hasLength(1));
        expect(durableOwners.single.id, firstOwner.id);
        expect(
          durableOwners.single.passwordHash,
          matchingOwners.single.passwordHash,
        );
        expect(durableOwners.single.updatedAt, matchingOwners.single.updatedAt);
      }, () => client);
    },
  );
}
