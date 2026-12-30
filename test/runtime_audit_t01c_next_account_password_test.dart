import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/localization/app_localizations.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_sync_settings.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/features/account/store_account_dashboard_page.dart';

import 'helpers/dart_library_source.dart';
import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  testWidgets(
    'AUD-T01C-NEXT-A03-SEC-012-FA-02 accepted remote result retries a late local owner write failure',
    (tester) async {
      m03UseWideView(tester);
      final fixture = await M03Fixture.open();
      final requestIds = <String>[];
      final receiptByRequestId = <String, Map<String, Object?>>{};
      var remotePasswordUpdates = 0;
      final client = MockClient((request) async {
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        final requestId = body['requestId'] as String;
        requestIds.add(requestId);
        final existing = receiptByRequestId[requestId];
        if (existing != null) {
          return http.Response(jsonEncode(existing), 200);
        }
        remotePasswordUpdates++;
        final result = <String, Object?>{
          'ok': true,
          'message': 'Password changed successfully.',
          'accountId': 'sec012-owner-account',
          'storeId': 'ST-M03AUDIT',
          'branchId': 'BR-M03AUDIT',
          'username': 'owner',
          'accountType': 'store_owner',
          'directSyncEnabled': false,
        };
        receiptByRequestId[requestId] = result;
        return http.Response(jsonEncode(result), 200);
      });
      addTearDown(client.close);
      await const VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://sec012-account.invalid',
      ).save();
      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'account',
        accountId: 'sec012-owner-account',
        storeId: 'ST-M03AUDIT',
        branchId: 'BR-M03AUDIT',
        subscriptionStatus: 'active',
        username: 'owner',
        accountType: 'store_owner',
        accountToken: 'sec012-account-token',
        refreshToken: 'sec012-refresh-token',
      ));
      final cache = AccountAuthCache.load()!;
      final usersBefore = LocalDatabaseService.getString('users_v1');
      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER sec012_reject_local_owner_write
        BEFORE INSERT ON local_key_values
        WHEN NEW.key = 'users_v1'
        BEGIN SELECT RAISE(ABORT, 'SEC-012 injected local owner write failure'); END
      ''');
      addTearDown(() => fixture.database.customStatement(
            'DROP TRIGGER IF EXISTS sec012_reject_local_owner_write',
          ));
      await http.runWithClient(() async {
        await tester.pumpWidget(m03App(StoreAccountDashboardPage(
          store: fixture.store,
          cache: cache,
          hasStoreIdentity: true,
          hasLocalStoreData: true,
          canRecoverStoreData: false,
          onRecoverStoreIdentity: () {},
          onRecoverStoreData: () async {},
          onLogout: () async {},
          onLocaleChanged: (_) {},
        )));
        await tester.pumpAndSettle();
        await tester.tap(find.widgetWithText(OutlinedButton, 'Account Settings'));
        await tester.pumpAndSettle();
        await tester.tap(find.text('Change password'));
        await tester.pumpAndSettle();
        final fields = find.byType(TextFormField);
        await tester.enterText(fields.at(0), M03Fixture.ownerPassword);
        await tester.enterText(fields.at(1), 'OwnerRemoteChanged456');
        await tester.enterText(fields.at(2), 'OwnerRemoteChanged456');
        await tester.tap(find.widgetWithText(FilledButton, 'Save password'));
        await tester.pumpAndSettle();

        expect(remotePasswordUpdates, 1);
        expect(requestIds, hasLength(1));
        expect(requestIds.single, isNotEmpty);
        expect(
          LocalDatabaseService.getString('account_password_change_pending_v1'),
          contains(requestIds.single),
        );
        expect(
          LocalDatabaseService.getString('account_password_change_pending_v1'),
          isNot(contains(M03Fixture.ownerPassword)),
        );
        expect(
          LocalDatabaseService.getString('account_password_change_pending_v1'),
          isNot(contains('OwnerRemoteChanged456')),
        );
        expect(LocalDatabaseService.getString('users_v1'), usersBefore);
        expect(
          await fixture.store.security.verifyAdminPassword(M03Fixture.ownerPassword),
          isTrue,
        );
        expect(
          await fixture.store.security.verifyAdminPassword('OwnerRemoteChanged456'),
          isFalse,
        );

        await fixture.database.customStatement(
          'DROP TRIGGER IF EXISTS sec012_reject_local_owner_write',
        );
        await tester.tap(find.widgetWithText(FilledButton, 'Save password'));
        await tester.pumpAndSettle();
        expect(remotePasswordUpdates, 1);
        expect(requestIds, hasLength(2));
        expect(requestIds[1], requestIds[0]);
        expect(LocalDatabaseService.getString('account_password_change_pending_v1'), isNull);
        expect(LocalDatabaseService.getString('users_v1'), isNot(usersBefore));
        expect(
          await fixture.store.security.verifyAdminPassword(M03Fixture.ownerPassword),
          isFalse,
        );
        expect(
          await fixture.store.security.verifyAdminPassword('OwnerRemoteChanged456'),
          isTrue,
        );
      }, () => client);
    },
  );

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
