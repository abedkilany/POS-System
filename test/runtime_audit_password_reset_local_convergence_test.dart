import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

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
}
