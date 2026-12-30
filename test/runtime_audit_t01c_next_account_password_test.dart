import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('AUD-T01C-NEXT-A03-SEC-012-RETRY-01 lost response reuses scoped request after reopen', () async {
    final file = File(
      '${Directory.systemTemp.path}/t01c-owner-password-${DateTime.now().microsecondsSinceEpoch}.sqlite',
    );
    final ids = <String>[];
    var calls = 0;
    final client = MockClient((request) async {
      final body = jsonDecode(request.body) as Map<String, dynamic>;
      ids.add(body['requestId'] as String);
      expect(body['accountId'], 'password-owner');
      expect(body['storeId'], 'ST-PASSWORD');
      expect(body['branchId'], 'BR-PASSWORD');
      calls++;
      if (calls == 1) return http.Response('lost response', 503);
      return http.Response(jsonEncode(<String, Object?>{
        'ok': true,
        'message': 'Password changed successfully.',
        'accountId': 'password-owner',
        'storeId': 'ST-PASSWORD',
        'branchId': 'BR-PASSWORD',
        'username': 'owner',
        'accountType': 'store_owner',
      }), 200);
    });
    var fixture = await M03Fixture.open(file: file);
    final service = AccountAuthService(client: client);
    final first = await service.changePassword(
      accountToken: 'scoped-account-token',
      currentPassword: 'password-owner-secret-in-persistence',
      newPassword: 'new-owner-secret-not-persisted',
      accountId: 'password-owner',
      storeId: 'ST-PASSWORD',
      branchId: 'BR-PASSWORD',
    );
    expect(first.ok, isFalse);
    final pending = LocalDatabaseService.getString(
      'account_password_change_pending_v1',
    );
    expect(pending, isNot(contains('password-owner-secret-in-persistence')));
    expect(pending, isNot(contains('new-owner-secret-not-persisted')));
    await fixture.close();

    fixture = await M03Fixture.open(file: file, preserveExistingIdentity: true);
    addTearDown(() async {
      await fixture.close();
      if (file.existsSync()) await file.delete();
    });
    final replay = await AccountAuthService(client: client).changePassword(
      accountToken: 'scoped-account-token',
      currentPassword: 'password-owner-secret-in-persistence',
      newPassword: 'new-owner-secret-not-persisted',
      accountId: 'password-owner',
      storeId: 'ST-PASSWORD',
      branchId: 'BR-PASSWORD',
    );
    expect(replay.ok, isTrue);
    expect(ids, hasLength(2));
    expect(ids.first, isNotEmpty);
    expect(ids[1], ids.first);
  });

  test('AUD-T01C-NEXT-A03-SEC-012-ROUTE-01 receipt binds transaction, scope, and protected result', () {
    final source = File('server_api/account/change-password.js').readAsStringSync();
    final lockedAccount = source.indexOf('for update of a');
    final receiptInsert = source.indexOf('insert into account_password_change_receipts');
    final passwordUpdate = source.indexOf('update app_accounts set password_hash');
    final sessionRevocation = source.indexOf('update auth_sessions set revoked_at');
    final protectedResult = source.indexOf('protectReplayReceipt(response');
    expect(lockedAccount, greaterThanOrEqualTo(0));
    expect(receiptInsert, greaterThan(lockedAccount));
    expect(passwordUpdate, greaterThan(receiptInsert));
    expect(sessionRevocation, greaterThan(passwordUpdate));
    expect(protectedResult, greaterThan(sessionRevocation));
    expect(source, contains('withTransaction(async (client)'));
    expect(source, contains('for update of a'));
    expect(source, contains('update auth_sessions set revoked_at'));
    expect(source, contains('account_id, store_id, branch_id, request_id'));
    expect(source, contains('createHmac(\'sha256\', accountSigningSecret())'));
    expect(source, contains('protectReplayReceipt(response'));
    expect(source, contains('unprotectReplayReceipt(receipt.protected_response'));
    expect(source, contains('Password change requestId was already used with a different request.'));
    expect(source, isNot(contains('current_password text')));
    expect(source, isNot(contains('new_password text')));
  });

  test('AUD-T01C-NEXT-A03-SEC-012-FA-01 owner retry ID survives local publication failure path', () {
    final source = File(
      'lib/features/account/store_account_dashboard_page.dart',
    ).readAsStringSync();
    final submit = extractDartMethodSource(
      source,
      'Future<void> _changePassword()',
    );
    final cachePublication = submit.indexOf('await AccountAuthService.cacheOnlineResult(');
    final localOwnerPublication = submit.indexOf(
      'await widget.store.security.applyStoreOwnerCredentials(',
    );
    final requestClear = submit.indexOf(
      'await AccountAuthService.clearPendingPasswordChangeRequestId();',
    );
    expect(cachePublication, greaterThanOrEqualTo(0));
    expect(localOwnerPublication, greaterThan(cachePublication));
    expect(requestClear, greaterThan(localOwnerPublication));
    expect(submit, contains('direct_password_changed_local_owner_not_updated'));
  });
}
