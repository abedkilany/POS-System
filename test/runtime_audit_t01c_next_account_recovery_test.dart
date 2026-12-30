import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';
import 'package:ventio/models/app_identity.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-NEXT-SEC-011 failed owner projection rolls back and retry commits one nonsecret receipt',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const storeId = 'ST-SEC011';
      const branchId = 'BR-SEC011';
      const storeName = 'SEC011 Recovery Store';
      const username = 'owner';
      const password = M03Fixture.ownerPassword;
      final identityBeforeRemoteClaim = fixture.store.runtime.identity.toJson();
      await AccountAuthCache.saveStrict(const AccountAuthCache(
        mode: 'login',
        accountId: 'sec011-account',
        storeId: storeId,
        branchId: branchId,
        subscriptionStatus: 'active',
        username: username,
        storeName: storeName,
        accountToken: 'sec011-control-plane-token',
        refreshToken: 'sec011-refresh-token',
        directSyncEnabled: true,
      ));
      final requestIds = <String>[];
      final serverReceipts = <String, Map<String, Object?>>{};
      var serverMutations = 0;
      var loseFirstResponse = true;
      final controlPlaneClient = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/sync/recovery/claim');
        final body = jsonDecode(request.body) as Map<String, dynamic>;
        expect(body['mode'], 'identity');
        expect(body['storeId'], storeId);
        expect(body['branchId'], branchId);
        final requestId = body['requestId'] as String;
        requestIds.add(requestId);
        final response = serverReceipts.putIfAbsent(requestId, () {
          serverMutations++;
          return <String, Object?>{
            'ok': true,
            'storeId': storeId,
            'branchId': branchId,
            'hostDeviceId': fixture.store.sync.deviceId,
            'deviceToken': 'sec011-recovered-device-token',
            'username': username,
            'loginName': '$username@sec011',
            'storeName': storeName,
            'storeSlug': 'sec011',
            'directSyncEnabled': true,
          };
        });
        if (loseFirstResponse) {
          loseFirstResponse = false;
          throw http.ClientException('response lost after claim receipt commit');
        }
        return http.Response(jsonEncode(response), 200);
      });
      final recoveryService = DirectControlPlaneService(
        fixture.store,
        client: controlPlaneClient,
      );
      const recoverySettings = VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'https://control-plane.example.test',
      );
      final lost = await recoveryService.recoverExistingStoreIdentityFromDirect(
        recoverySettings,
        storeId: storeId,
        branchId: branchId,
        deferLocalIdentityApply: true,
      );
      expect(lost.ok, isFalse);
      final remoteResult =
          await recoveryService.recoverExistingStoreIdentityFromDirect(
        recoverySettings,
        storeId: storeId,
        branchId: branchId,
        deferLocalIdentityApply: true,
      );
      expect(remoteResult.ok, isTrue);
      expect(remoteResult.requestId, isNotEmpty);
      expect(serverMutations, 1);
      expect(requestIds, hasLength(2));
      expect(requestIds.first, remoteResult.requestId);
      expect(requestIds.last, remoteResult.requestId);
      expect(fixture.store.runtime.identity.toJson(), identityBeforeRemoteClaim);
      final pendingIntentRows = await fixture.database.customSelect(
        "SELECT value FROM settings WHERE key LIKE 'direct_identity_recovery_intent_v1_%'",
      ).get();
      expect(pendingIntentRows, hasLength(1));
      expect(
        (jsonDecode(pendingIntentRows.single.read<String>('value'))
            as Map<String, dynamic>)['requestId'],
        remoteResult.requestId,
      );
      final receiptKey =
          'owner_recovery_projection_receipt_v1_${sha256.convert(utf8.encode(remoteResult.requestId))}';

      final identityBefore = fixture.store.runtime.identity.toJson();
      final profileBefore = fixture.store.runtime.profile.toJson();
      final usersBefore = (await BusinessSqliteStore.readUsers(fixture.database))
          .map((user) => user.toJson())
          .toList(growable: false);
      final rolesBefore = (await BusinessSqliteStore.readRoles(fixture.database))
          .map((role) => role.toJson())
          .toList(growable: false);
      final sessionBefore = LocalDatabaseService.getString('active_user_v1');

      await fixture.database.customStatement('''
        CREATE TEMP TRIGGER t01c_sec011_reject_owner_projection
        BEFORE INSERT ON app_users
        WHEN NEW.username = 'owner'
        BEGIN SELECT RAISE(ABORT, 'T01C SEC-011 local owner projection failure'); END
      ''');
      try {
        await expectLater(
          fixture.store.security.recoverOnlineStoreOwnerIdentity(
            storeId: remoteResult.identity!.storeId,
            branchId: remoteResult.identity!.branchId,
            storeName: remoteResult.storeName,
            username: remoteResult.username,
            password: password,
            hostDeviceId: remoteResult.identity!.hostDeviceId,
            deviceToken: remoteResult.identity!.deviceToken,
            deviceRole: remoteResult.identity!.deviceRole,
            syncMode: remoteResult.identity!.syncMode,
            recoveryRequestId: remoteResult.requestId,
          ),
          throwsA(predicate<Object>(
            (error) => error.toString().contains('T01C SEC-011 local owner projection failure'),
          )),
        );
      } finally {
        await fixture.database.customStatement(
          'DROP TRIGGER IF EXISTS t01c_sec011_reject_owner_projection',
        );
      }

      expect(fixture.store.runtime.identity.toJson(), identityBefore);
      expect(fixture.store.runtime.profile.toJson(), profileBefore);
      expect(
        (await BusinessSqliteStore.readUsers(fixture.database))
            .map((user) => user.toJson())
            .toList(),
        usersBefore,
      );
      expect(
        (await BusinessSqliteStore.readRoles(fixture.database))
            .map((role) => role.toJson())
            .toList(),
        rolesBefore,
      );
      expect(LocalDatabaseService.getString('active_user_v1'), sessionBefore);
      expect(LocalDatabaseService.getString(receiptKey), isNull);
      expect(
        await fixture.database.customSelect(
          "SELECT key FROM settings WHERE key LIKE 'direct_identity_recovery_intent_v1_%'",
        ).get(),
        hasLength(1),
      );

      final replayedRemoteResult =
          await recoveryService.recoverExistingStoreIdentityFromDirect(
        recoverySettings,
        storeId: storeId,
        branchId: branchId,
        deferLocalIdentityApply: true,
      );
      expect(replayedRemoteResult.ok, isTrue);
      expect(replayedRemoteResult.requestId, remoteResult.requestId);
      expect(serverMutations, 1);
      expect(requestIds, hasLength(3));
      expect(requestIds.every((id) => id == remoteResult.requestId), isTrue);
      await fixture.store.security.recoverOnlineStoreOwnerIdentity(
        storeId: replayedRemoteResult.identity!.storeId,
        branchId: replayedRemoteResult.identity!.branchId,
        storeName: replayedRemoteResult.storeName,
        username: replayedRemoteResult.username,
        password: password,
        hostDeviceId: replayedRemoteResult.identity!.hostDeviceId,
        deviceToken: replayedRemoteResult.identity!.deviceToken,
        deviceRole: replayedRemoteResult.identity!.deviceRole,
        syncMode: replayedRemoteResult.identity!.syncMode,
        recoveryRequestId: replayedRemoteResult.requestId,
      );
      await recoveryService.clearIdentityRecoveryIntent(
        requestId: replayedRemoteResult.requestId,
        storeId: storeId,
        branchId: branchId,
        deviceId: fixture.store.sync.deviceId,
      );
      expect(
        await fixture.database.customSelect(
          "SELECT key FROM settings WHERE key LIKE 'direct_identity_recovery_intent_v1_%'",
        ).get(),
        isEmpty,
      );
      expect(fixture.store.runtime.identity.storeId, storeId);
      expect(fixture.store.runtime.identity.branchId, branchId);
      expect(fixture.store.runtime.profile.name, storeName);
      expect(await BusinessSqliteStore.readUsers(fixture.database), hasLength(1));
      expect(LocalDatabaseService.getString('active_user_v1'), isNotEmpty);
      final receipt = LocalDatabaseService.getString(receiptKey)!;
      final receiptJson = jsonDecode(receipt) as Map<String, dynamic>;
      expect(receiptJson['storeId'], storeId);
      expect(receiptJson['branchId'], branchId);
      expect(receiptJson['username'], username);
      expect(receiptJson['userId'], isNotEmpty);
      expect(receiptJson['deviceRole'], 'host');
      expect(receiptJson['hostDeviceId'], fixture.store.sync.deviceId);
      expect(receiptJson['deviceId'], fixture.store.sync.deviceId);
      expect(receiptJson['activateUser'], isTrue);
      expect(receipt, isNot(contains(password)));
      expect(receipt, isNot(contains('accountToken')));
      expect(receipt, isNot(contains('sec011-control-plane-token')));
      expect(receipt, isNot(contains('sec011-refresh-token')));
      expect(receipt, isNot(contains('sec011-recovered-device-token')));
      final usersAfterCommit = (await BusinessSqliteStore.readUsers(fixture.database))
          .map((user) => user.toJson())
          .toList(growable: false);
      final identityAfterCommit = fixture.store.runtime.identity.toJson();

      await fixture.store.security.recoverOnlineStoreOwnerIdentity(
        storeId: replayedRemoteResult.identity!.storeId,
        branchId: replayedRemoteResult.identity!.branchId,
        storeName: replayedRemoteResult.storeName,
        username: replayedRemoteResult.username,
        password: password,
        hostDeviceId: replayedRemoteResult.identity!.hostDeviceId,
        deviceToken: replayedRemoteResult.identity!.deviceToken,
        deviceRole: replayedRemoteResult.identity!.deviceRole,
        syncMode: replayedRemoteResult.identity!.syncMode,
        recoveryRequestId: replayedRemoteResult.requestId,
      );
      expect(fixture.store.runtime.identity.toJson(), identityAfterCommit);
      expect(
        (await BusinessSqliteStore.readUsers(fixture.database))
            .map((user) => user.toJson())
            .toList(),
        usersAfterCommit,
      );

      await expectLater(
        fixture.store.security.recoverOnlineStoreOwnerIdentity(
          storeId: replayedRemoteResult.identity!.storeId,
          branchId: replayedRemoteResult.identity!.branchId,
          storeName: 'Changed scope',
          username: username,
          password: password,
          hostDeviceId: replayedRemoteResult.identity!.hostDeviceId,
          deviceToken: replayedRemoteResult.identity!.deviceToken,
          deviceRole: replayedRemoteResult.identity!.deviceRole,
          syncMode: replayedRemoteResult.identity!.syncMode,
          recoveryRequestId: replayedRemoteResult.requestId,
        ),
        throwsStateError,
      );
      await expectLater(
        fixture.store.security.recoverOnlineStoreOwnerIdentity(
          storeId: replayedRemoteResult.identity!.storeId,
          branchId: replayedRemoteResult.identity!.branchId,
          storeName: storeName,
          username: username,
          password: password,
          hostDeviceId: replayedRemoteResult.identity!.hostDeviceId,
          deviceToken: replayedRemoteResult.identity!.deviceToken,
          deviceRole: DeviceRole.client,
          syncMode: SyncMode.lanOnly,
          recoveryRequestId: replayedRemoteResult.requestId,
        ),
        throwsStateError,
      );
    },
  );
}
