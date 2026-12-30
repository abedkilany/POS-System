import 'dart:convert';

import 'package:crypto/crypto.dart';
import 'package:drift/drift.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/storage/sqlite/business_sqlite_store.dart';

import 'runtime_audit_t01c_m03_fixture.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test(
    'AUD-T01C-NEXT-SEC-011 failed owner projection rolls back and retry commits one nonsecret receipt',
    () async {
      final fixture = await M03Fixture.open();
      addTearDown(fixture.close);
      const requestId = 'AUD-T01C-NEXT-SEC-011-OWNER-REPLAY';
      const storeId = 'ST-SEC011';
      const branchId = 'BR-SEC011';
      const storeName = 'SEC011 Recovery Store';
      const username = 'owner';
      const password = M03Fixture.ownerPassword;
      final receiptKey =
          'owner_recovery_projection_receipt_v1_${sha256.convert(utf8.encode(requestId))}';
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
        BEFORE INSERT ON settings
        WHEN NEW.key = 'users_v1'
        BEGIN SELECT RAISE(ABORT, 'T01C SEC-011 local owner projection failure'); END
      ''');
      try {
        await expectLater(
          fixture.store.security.recoverOnlineStoreOwnerIdentity(
            storeId: storeId,
            branchId: branchId,
            storeName: storeName,
            username: username,
            password: password,
            recoveryRequestId: requestId,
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

      await fixture.store.security.recoverOnlineStoreOwnerIdentity(
        storeId: storeId,
        branchId: branchId,
        storeName: storeName,
        username: username,
        password: password,
        recoveryRequestId: requestId,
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
      expect(receipt, isNot(contains(password)));
      expect(receipt, isNot(contains('accountToken')));
      final usersAfterCommit = (await BusinessSqliteStore.readUsers(fixture.database))
          .map((user) => user.toJson())
          .toList(growable: false);
      final identityAfterCommit = fixture.store.runtime.identity.toJson();

      await fixture.store.security.recoverOnlineStoreOwnerIdentity(
        storeId: storeId,
        branchId: branchId,
        storeName: storeName,
        username: username,
        password: password,
        recoveryRequestId: requestId,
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
          storeId: storeId,
          branchId: branchId,
          storeName: 'Changed scope',
          username: username,
          password: password,
          recoveryRequestId: requestId,
        ),
        throwsStateError,
      );
    },
  );
}
