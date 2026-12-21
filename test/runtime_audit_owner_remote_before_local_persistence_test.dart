import 'dart:convert';
import 'dart:io';

import 'package:drift/drift.dart' hide isNotNull;
import 'package:flutter_test/flutter_test.dart';
import 'package:ventio/core/services/account_auth_service.dart';
import 'package:ventio/core/services/local_database_service.dart';
import 'package:ventio/core/services/direct_control_plane_service.dart';
import 'package:ventio/core/storage/sqlite/sqlite_migration_manager.dart';
import 'package:ventio/models/app_user.dart';

import 'phase5_manufacturing_transfer_test.dart' as support;

void main() {
  tearDown(support.shutdownPhase5SqliteStoreForTesting);

  test(
    'protected owner profile updates remotely before failed local persistence (R63)',
    () async {
      final store = await support.readyPhase5SqliteStore();
      final database = SqliteMigrationManager.database!;
      final original = store.security.users.singleWhere(
        (user) => user.isSystem && user.roleId == 'admin',
      );
      final oldName = original.fullName;
      var remoteProfileUpdateSeen = false;
      final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
      server.listen((request) async {
        final body = await utf8.decoder.bind(request).join();
        request.response
          ..statusCode = HttpStatus.ok
          ..headers.contentType = ContentType.json;
        if (request.uri.path == '/api/auth/session') {
          request.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'accountType': 'store_owner',
            'storeId': 'ST-PHASE5',
            'accountToken': 'owner-session-token',
            'refreshToken': 'owner-refresh-token',
          }));
        } else if (request.uri.path == '/api/account/owner-profile') {
          remoteProfileUpdateSeen = true;
          expect(request.method, 'PATCH');
          expect(request.headers.value(HttpHeaders.authorizationHeader),
              'Bearer owner-session-token');
          expect(jsonDecode(body)['fullName'], 'Remote Owner Name');
          request.response.write(jsonEncode(<String, dynamic>{
            'ok': true,
            'accountType': 'store_owner',
            'storeId': 'ST-PHASE5',
            'username': original.username,
            'fullName': 'Remote Owner Name',
            'accountToken': 'owner-session-token',
          }));
        } else {
          request.response
            ..statusCode = HttpStatus.notFound
            ..write(jsonEncode(<String, dynamic>{'ok': false}));
        }
        await request.response.close();
      });
      addTearDown(server.close);

      await AccountAuthCache.save(const AccountAuthCache(
        mode: 'account',
        accountId: 'phase5-account',
        storeId: 'ST-PHASE5',
        branchId: 'BR-PHASE5',
        subscriptionStatus: 'active',
        username: 'owner',
        accountType: 'store_owner',
        accountToken: 'owner-session-token',
        refreshToken: 'owner-refresh-token',
      ));
      await VpsControlPlaneSettings(
        enabled: true,
        apiBaseUrl: 'http://127.0.0.1:${server.port}',
      ).save();
      await database.customStatement('''
        CREATE TRIGGER reject_owner_local_user_write
        BEFORE INSERT ON app_users
        WHEN NEW.id = '${original.id}'
        BEGIN
          SELECT RAISE(ABORT, 'injected local user persistence failure');
        END
      ''');

      await expectLater(
        store.security.addOrUpdateUser(
          original.copyWith(fullName: 'Remote Owner Name'),
        ),
        throwsA(anything),
      );

      expect(remoteProfileUpdateSeen, isTrue);
      final persistedRows = await database.customSelect(
        'SELECT full_name AS fullName FROM app_users WHERE id = ?',
        variables: <Variable<Object>>[Variable<String>(original.id)],
      ).get();
      expect(persistedRows, hasLength(1));
      expect(persistedRows.single.data['fullName'], oldName);
      expect(
        store.security.users.singleWhere((user) => user.id == original.id)
            .fullName,
        'Remote Owner Name',
      );
      await database.customStatement(
        'DROP TRIGGER reject_owner_local_user_write',
      );
    },
  );
}
