import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';

import 'helpers/dart_library_source.dart';

void main() {
  test('AUD-T01C-NEXT-A03-SEC-010 support reset retains one replay identity',
      () async {
    final requests = <http.Request>[];
    final service = AccountAuthService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, dynamic>{'ok': true, 'message': 'reset'}),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }),
    );
    const requestId = 'audit-sec010-reset-intent';
    final first = await service.confirmSupportPasswordReset(
      loginName: 'owner@phase5-store',
      resetCode: 'AUDIT-RESET-CODE',
      newPassword: 'ResetPass456',
      requestId: requestId,
    );
    final replay = await service.confirmSupportPasswordReset(
      loginName: 'owner@phase5-store',
      resetCode: 'AUDIT-RESET-CODE',
      newPassword: 'ResetPass456',
      requestId: requestId,
    );

    expect(first.ok, isTrue);
    expect(replay.ok, isTrue);
    expect(requests, hasLength(2));
    expect(requests.map((request) => request.headers['idempotency-key']),
        everyElement(requestId));
    expect(requests.map((request) => request.url.path),
        everyElement(endsWith('/api/auth/password-reset')));
    expect(jsonDecode(requests.first.body), jsonDecode(requests.last.body));
  });

  test('AUD-T01C-NEXT-A03-SEC-013 registration intent carries stable identity',
      () async {
    final requests = <http.Request>[];
    final service = AccountAuthService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, dynamic>{'ok': true, 'message': 'registered'}),
          201,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }),
    );
    const requestId = 'audit-sec013-registration-intent';
    for (var i = 0; i < 2; i++) {
      await service.register(
        username: 'owner',
        password: 'OwnerPass456',
        fullName: 'Administrator',
        storeName: 'phase5-store',
        requestId: requestId,
      );
    }

    expect(requests, hasLength(2));
    expect(requests.map((request) => request.headers['idempotency-key']),
        everyElement(requestId));
    expect(requests.map((request) => request.url.path),
        everyElement(endsWith('/api/auth/register')));
    expect(jsonDecode(requests.first.body), jsonDecode(requests.last.body));
  });

  test('AUD-T01C-NEXT-A03-SEC-011 owner profile replay retains request identity',
      () async {
    final requests = <http.Request>[];
    final service = AccountAuthService(
      client: MockClient((request) async {
        requests.add(request);
        return http.Response(
          jsonEncode(<String, dynamic>{
            'ok': true,
            'operationRequestId': 'audit-sec011-owner-update',
          }),
          200,
          headers: const <String, String>{'content-type': 'application/json'},
        );
      }),
    );
    const requestId = 'audit-sec011-owner-update';
    for (var i = 0; i < 2; i++) {
      await service.updateOwnerProfile(
        accountToken: 'authorized-token',
        username: 'owner',
        fullName: 'Administrator',
        newPassword: 'OwnerPass456',
        requestId: requestId,
      );
    }

    expect(requests, hasLength(2));
    expect(requests.map((request) => request.headers['idempotency-key']),
        everyElement(requestId));
    expect(requests.map((request) => request.url.path),
        everyElement(endsWith('/api/account/owner-profile')));
    expect(jsonDecode(requests.first.body), jsonDecode(requests.last.body));
  });

  test('AUD-T01C-NEXT-A03 recovery callers persist the operation ID until local projection',
      () {
    final source = readDartLibrarySource(
      'lib/features/security/login_gate_page_methods_02.dart',
    );
    final resetStart = source.indexOf('Future<void> _openSupportPasswordReset()');
    final setupStart = source.indexOf('Future<void> _completeInitialSetup()');
    expect(resetStart, greaterThanOrEqualTo(0));
    expect(setupStart, greaterThan(resetStart));
    final reset = source.substring(resetStart, setupStart);
    final setup = source.substring(setupStart);
    expect(reset, contains("loadOrCreateRequestId('support_password_reset')"));
    expect(reset, contains('requestId: requestId'));
    expect(reset, contains('applySupportPasswordResetToLocalUser('));
    expect(reset, contains("clearRequestId('support_password_reset')"));
    expect(setup, contains("loadOrCreateRequestId('initial_registration')"));
    expect(setup, contains('requestId: requestId'));
    expect(setup, contains('recoverOnlineStoreOwnerIdentity('));
    expect(setup, contains("clearRequestId('initial_registration')"));
    expect(setup.indexOf('recoverOnlineStoreOwnerIdentity('),
        lessThan(setup.indexOf('cacheOnlineResult(')));
    expect(setup.indexOf('cacheOnlineResult('),
        lessThan(setup.indexOf('_setAuthCache(cached)')));
    expect(setup.indexOf('_setAuthCache(cached)'),
        lessThan(setup.indexOf('widget.store.security.logout()')));
  });

  test('AUD-T01C-NEXT-A03-SEC-011 requires a correlated remote receipt', () {
    final source = readDartLibrarySource(
      'lib/data/app_store_identity_users_authentication.dart',
    );
    final start = source.indexOf('Future<void> _syncStoreOwnerUserToControlPlane(');
    final end = source.indexOf('\n  AppUser? get storeOwnerUser', start);
    expect(start, greaterThanOrEqualTo(0));
    expect(end, greaterThan(start));
    final update = source.substring(start, end);
    expect(update, contains("loadOrCreateRequestId('owner_profile_update')"));
    expect(update, contains('requestId: requestId'));
    expect(update, contains('result.operationRequestId'));
    expect(update, contains('result.operationRequestId != requestId'));
    expect(update, contains('throw AppStoreActionException'));
    // The request ID remains until the outer local user projection succeeds.
    expect(update, isNot(contains("clearRequestId('owner_profile_update')")));
    final persistence = readDartLibrarySource(
      'lib/data/app_store_identity_users_credentials_persistence.dart',
    );
    final clear = persistence.indexOf("clearRequestId('owner_profile_update')");
    expect(clear, greaterThan(persistence.indexOf('await _saveRolesAndUsers();')));
    expect(clear, greaterThan(persistence.indexOf('await _saveSyncStateOnly();')));
    expect(clear, greaterThan(persistence.indexOf('await AuditLogger.record(')));
  });

  test('AUD-T01C-NEXT-A03-SEC-010 reset commits grant, password, sessions and receipt',
      () {
    final source = readDartFileSource('server_api/auth/password-reset.js');
    final begin = source.indexOf("await client.query('begin')");
    final accountLock = source.indexOf('for update of a');
    final replay = source.indexOf("operation = 'support-password-reset'");
    final mismatch = source.indexOf('Request ID was already used for a different password reset.');
    final consume = source.indexOf('update password_reset_grants set used_at = now()');
    final passwordWrite = source.indexOf('update app_accounts set password_hash');
    final revoke = source.indexOf('update auth_sessions set revoked_at');
    final receiptWrite = source.indexOf('insert into auth_operation_receipts');
    final commit = source.indexOf("await client.query('commit')", receiptWrite);

    expect(begin, greaterThanOrEqualTo(0));
    expect(accountLock, greaterThan(begin));
    expect(replay, greaterThan(accountLock));
    expect(mismatch, greaterThan(replay));
    expect(consume, greaterThan(replay));
    expect(source, contains('used_at is null and expires_at > now() returning id'));
    expect(source, contains('return res.status(200).json(receipts.rows[0].response_json)'));
    expect(passwordWrite, greaterThan(consume));
    expect(revoke, greaterThan(passwordWrite));
    expect(receiptWrite, greaterThan(revoke));
    expect(commit, greaterThan(receiptWrite));
  });

  test('AUD-T01C-NEXT-A03-SEC-013 registration atomically receipts provision without tokens',
      () {
    final source = readDartFileSource('server_api/auth/register.js');
    final begin = source.indexOf("await client.query('begin')");
    final accountInsert = source.indexOf('insert into app_accounts', begin);
    final storeInsert = source.indexOf('insert into app_stores', accountInsert);
    final subscriptionInsert = source.indexOf('insert into app_subscriptions', storeInsert);
    final receiptInsert = source.indexOf('insert into auth_operation_receipts', subscriptionInsert);
    final transactionCommit = source.indexOf("await client.query('commit')", receiptInsert);
    final sessionMint = source.indexOf('const tokens = await createAuthSession', transactionCommit);
    final responseTokens = source.indexOf('accountToken: tokens.accountToken', sessionMint);
    final responseObject = source.substring(source.indexOf('response = {', subscriptionInsert), receiptInsert);

    expect(begin, greaterThanOrEqualTo(0));
    expect(accountInsert, greaterThan(begin));
    expect(storeInsert, greaterThan(accountInsert));
    expect(subscriptionInsert, greaterThan(storeInsert));
    expect(receiptInsert, greaterThan(subscriptionInsert));
    expect(transactionCommit, greaterThan(receiptInsert));
    expect(sessionMint, greaterThan(transactionCommit));
    expect(responseTokens, greaterThan(sessionMint));
    expect(responseObject, isNot(contains('accountToken')));
    expect(responseObject, isNot(contains('refreshToken')));
    expect(source, contains('Request ID was already used for a different registration.'));
    expect(source, contains('response = prior.rows[0].response_json'));
  });

  test('AUD-T01C-NEXT-A03-SEC-011 owner profile receipts omit credential data', () {
    final source = readDartFileSource('server_api/account/owner-profile.js');
    final begin = source.indexOf("await client.query('begin')");
    final accountLock = source.indexOf('for update of a');
    final replay = source.indexOf("operation = 'owner-profile'");
    final mismatch = source.indexOf('Request ID was already used for a different owner-profile update.');
    final passwordHashUpdate = source.indexOf('password_hash = $4');
    final receiptWrite = source.indexOf('insert into auth_operation_receipts');
    final responseJson = source.indexOf('JSON.stringify(response)', receiptWrite);
    final commit = source.indexOf("await client.query('commit')", receiptWrite);

    expect(begin, greaterThanOrEqualTo(0));
    expect(accountLock, greaterThan(begin));
    expect(replay, greaterThan(accountLock));
    expect(mismatch, greaterThan(replay));
    expect(passwordHashUpdate, greaterThan(replay));
    expect(receiptWrite, greaterThan(passwordHashUpdate));
    expect(responseJson, greaterThan(receiptWrite));
    expect(commit, greaterThan(responseJson));
    expect(source, contains('request_fingerprint !== fingerprint'));
    expect(source, contains('return res.status(200).json(receipts.rows[0].response_json)'));
    expect(source, contains('operationRequestId: requestId'));
    expect(source, isNot(contains('newPassword: newPassword')));
  });
}
