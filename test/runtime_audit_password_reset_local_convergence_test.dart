import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'remote reset success does not imply local password changed when user is missing (R62)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final service = AccountAuthService(
        client: MockClient((_) async => http.Response(
              jsonEncode(<String, dynamic>{'ok': true, 'message': 'reset'}),
              200,
              headers: const <String, String>{
                'content-type': 'application/json',
              },
            )),
      );

      final remoteResult = await service.confirmSupportPasswordReset(
        loginName: 'missing_local_owner@phase5-store',
        resetCode: 'AUDIT-RESET-CODE',
        newPassword: 'NewOwnerPass123',
      );
      expect(remoteResult.ok, isTrue);

      final localApplied = await store.security.applySupportPasswordResetToLocalUser(
        username: 'missing_local_owner',
        newPassword: 'NewOwnerPass123',
      );

      expect(localApplied, isFalse);
      expect(
        store.security.users.any(
          (user) => user.username == 'missing_local_owner',
        ),
        isFalse,
      );
      expect(await store.security.login('owner', 'OwnerPass123'), isTrue);
    },
  );

  test('SEC-010 support reset replay repairs local credential after SQLite failure',
      () async {
    final store = await support.readyPhase5SqliteStore();
    final db = SqliteMigrationManager.database!;
    const loginName = 'owner@phase5-store';
    const resetCode = 'AUDIT-SEC010-GRANT';
    const newPassword = 'SEC010NextOwnerPass123';
    final requests = <Map<String, dynamic>>[];
    final api = AccountAuthService(client: MockClient((request) async {
      expect(request.url.path, '/api/auth/password-reset');
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      requests.add(body);
      return http.Response(jsonEncode({'ok': true, 'loginName': loginName}), 200);
    }));

    final requestId = await AccountAuthService.pendingSupportPasswordResetIntent(loginName);
    Future<AccountAuthResult> reset(String id) => api.confirmSupportPasswordReset(
      loginName: loginName,
      resetCode: resetCode,
      newPassword: newPassword,
      requestId: id,
    );
    Future<bool> reconcile() => store.security.applySupportPasswordResetToLocalUser(
      username: 'owner',
      newPassword: newPassword,
    );
    Future<String> durableHash() async => (await db.customSelect(
      "SELECT password_hash FROM app_users WHERE username = 'owner'",
    ).getSingle()).read<String>('password_hash');
    final previous = store.security.users.singleWhere((user) => user.username == 'owner');
    expect((await reset(requestId)).ok, isTrue);

    await db.customStatement('''
      CREATE TEMP TRIGGER sec010_block_local_reset BEFORE UPDATE ON app_users
      WHEN NEW.username = 'owner'
      BEGIN SELECT RAISE(ABORT, 'SEC-010 local reset fault'); END
    ''');
    await expectLater(
      reconcile(),
      throwsA(predicate<Object>(
        (error) => error.toString().contains('SEC-010 local reset fault'),
      )),
    );
    expect(
      store.security.users.singleWhere((user) => user.id == previous.id).passwordHash,
      previous.passwordHash,
    );
    expect(await durableHash(), previous.passwordHash);
    expect(await store.security.login('owner', 'OwnerPass123'), isTrue);
    await db.customStatement('DROP TRIGGER sec010_block_local_reset');

    final pending = await AccountAuthService.pendingSupportPasswordResetIntent(loginName);
    expect(pending, requestId);
    expect((await reset(pending)).ok, isTrue);
    expect(requests.map((body) => body['requestId']), [requestId, requestId]);
    expect(await reconcile(), isTrue);
    final committed = store.security.users.singleWhere((user) => user.id == previous.id);
    expect(await durableHash(), committed.passwordHash);
    expect(await reconcile(), isTrue);
    expect(await durableHash(), committed.passwordHash);
    expect(
      store.security.users.singleWhere((user) => user.id == previous.id).toJson(),
      committed.toJson(),
    );
    expect(await store.security.login('owner', newPassword), isTrue);
    await AccountAuthService.completeSupportPasswordResetIntent(
      loginName: loginName,
      requestId: requestId,
    );
    expect(await AccountAuthService.pendingSupportPasswordResetIntent(loginName),
        isNot(requestId));
    final receipts = await db.customSelect(
      "SELECT value FROM settings WHERE key LIKE 'support_password_reset_intent_v1_%'",
    ).get();
    expect(receipts, hasLength(1));
    final localIntent = receipts.single.read<String>('value');
    expect(localIntent, isNot(contains(resetCode)));
    expect(localIntent, isNot(contains(newPassword)));
    expect(LocalDatabaseService.isSqliteAuthoritative, isTrue);
  });
}
